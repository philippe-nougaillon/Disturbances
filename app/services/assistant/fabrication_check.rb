# frozen_string_literal: true

module Assistant
  # Relève dans une réponse les dates, les horaires, les nombres et les noms propres que rien n'a fournis au modèle.
  class FabricationCheck < ApplicationService
    Reading = Struct.new(:dates, :times, :numbers, :rest)

    MONTHS = %w[janvier février mars avril mai juin juillet août septembre octobre novembre décembre].freeze
    # Mots à majuscule admis sans source : le vocabulaire de l'application, les jours et les mois.
    ALLOWED = (%w[disturbances ter sncf fluo tgv grand est ia xls perturbations suppressions services statistiques gares filtres
                  sources utilisateurs audit trail lundi mardi mercredi jeudi vendredi samedi dimanche] +
               MONTHS.map { |month| I18n.transliterate(month) }).freeze
    DEDUCTION = /\A[\s>_#*-]*(?:déduction|supposition)\s*:/i
    DAY = '(\d{1,2}|1er)'
    ISO_DATE = /\b(\d{4})-(\d{2})-(\d{2})\b/
    ISO_MONTH = /\b(\d{4})-(0[1-9]|1[0-2])\b(?!-\d)/
    NUMERIC_DATE = %r{\b(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b}
    WRITTEN_DATE = /\b#{DAY}(?:\s+(?:au|et)\s+#{DAY})?\s+(#{MONTHS.join('|')})(?:\s+(\d{4}))?/i
    MONTH_AND_YEAR = /\b(#{MONTHS.join('|')})\s+(\d{4})\b/i
    LONE_DAY = /\b(?:le|au|du)\s+#{DAY}\b(?!\s?(?:h\b|heures?\b|%|[.,:]\d))/i
    TIME = /(?<![\d,.])(\d{1,2})\s?(?:[hH]\s?|:)(\d{2})(?!\d)/
    ROUND_HOUR = /(?<![\d,.])(\d{1,2})\s?(?:heures?|[hH])(?![[:alnum:]])/
    NUMBER = /(?<![[:alpha:]\d])(\d{1,3}(?: \d{3})+|\d+)(?:[.,](\d+))?(\s?%)?/
    # Retards en minutes donnés par les sources : dans un libellé (« Retard estimé de 90 min ») ou dans une demande à un outil.
    DELAY = /(\d+)\s?min\b|"(?:min|exact)_delay":\s*"?(\d+)/
    WORD = /[[:alpha:]][[:alpha:]'’-]*/
    SENTENCE_START = /(?:\A[\s>#_•–—-]*|[.!?…:|«"“][\s_]*)\z/
    # Espaces insécables, large et fine, que le modèle met dans les grands nombres.
    HARD_SPACES = "  "

    # Les sources sont ce que le modèle a lu pendant la conversation : résultats de ses outils, demandes qu'il leur a faites,
    # questions et réponses déjà échangées. Le vocabulaire (sa consigne, la description de ses outils) ne justifie que des mots.
    def initialize(answer, sources, today = Date.current, vocabulary = [])
      @answer = answer.to_s
      @sources = sources.map { |source| source.to_s.lines.grep_v(DEDUCTION).join }
      @today = today
      @vocabulary = vocabulary
    end

    def call
      read = @sources.map { |source| read(source) }
      @dates = read.flat_map(&:dates) << [@today.year, @today.month, @today.day]
      @times = read.flat_map(&:times)
      @delays = @sources.flat_map { |source| source.scan(DELAY) }.flatten.compact.to_set(&:to_i)
      @numbers = read.flat_map(&:numbers).map(&:first) + @sources.flat_map { |source| list_sizes(source) }
      @periods = @sources.filter_map { |source| period(source) }
      @words = (@sources + @vocabulary).flat_map { |text| text.to_s.scan(/[[:alpha:]]+/) }
                                       .to_set { |word| I18n.transliterate(word).downcase }.merge(ALLOWED)

      # « Déduction : » seule sur sa ligne annonce les lignes qui la suivent, jusqu'à la première ligne vide.
      announced = false
      @answer.lines.flat_map do |line|
        text = line.tr('*`', ' ').sub(/\A[\s>#_-]*\d+[.)]\s+/, '')
        announced = false if text.strip.empty?
        deduction = announced || text.match?(DEDUCTION)
        announced = true if text.sub(DEDUCTION, '').strip.empty? && text.match?(DEDUCTION)
        unsourced(text, deduction)
      end.uniq
    end

    private

    def unsourced(line, deduction)
      found = read(line)
      missing = found.dates.reject { |year, month, day| date_read?(year, month, day) }.map(&:last)
      missing += found.times.reject { |hour, minute| time_read?(hour, minute) }.map(&:last)
      missing += found.numbers.reject { |value, percentage| number_allowed?(value, percentage) }.map(&:last) unless deduction
      missing + unknown_names(found.rest)
    end

    def read(text)
      reading = Reading.new([], [], [], text.tr(HARD_SPACES, '  '))
      take(reading, ISO_DATE) { |m| reading.dates << [m[1].to_i, m[2].to_i, m[3].to_i, m[0]] }
      take(reading, ISO_MONTH) { |m| reading.dates << [m[1].to_i, m[2].to_i, nil, m[0]] }
      take(reading, NUMERIC_DATE) { |m| reading.dates << [m[3]&.to_i, m[2].to_i, m[1].to_i, m[0]] }
      take(reading, WRITTEN_DATE) do |m|
        [m[1], m[2]].compact.each { |day| reading.dates << [m[4]&.to_i, month_number(m[3]), day.to_i, m[0]] }
      end
      take(reading, MONTH_AND_YEAR) { |m| reading.dates << [m[2].to_i, month_number(m[1]), nil, m[0]] }
      take(reading, LONE_DAY) { |m| reading.dates << [nil, nil, m[1].to_i, m[0]] }
      take(reading, TIME) { |m| reading.times << [m[1].to_i, m[2].to_i, m[0]] }
      take(reading, ROUND_HOUR) { |m| reading.times << [m[1].to_i, 0, m[0]] }
      take(reading, NUMBER) { |m| reading.numbers << ["#{m[1].delete(' ')}.#{m[2] || 0}".to_f, m[3].present?, m[0].strip] }
      reading
    end

    def take(reading, pattern)
      reading.rest = reading.rest.gsub(pattern) do
        yield Regexp.last_match
        ' '
      end
    end

    def month_number(name)
      MONTHS.index(name.downcase) + 1
    end

    # Le modèle peut dire « 3 gares » d'une liste de trois que l'outil n'a pas comptée.
    def list_sizes(source)
      sizes(JSON.parse(source))
    rescue JSON::ParserError
      []
    end

    def sizes(value)
      children = value.is_a?(Hash) ? value.values : value
      return [] unless children.is_a?(Array)

      (value.is_a?(Array) ? [value.size.to_f] : []) + children.flat_map { |child| sizes(child) }
    end

    def date_read?(year, month, day)
      return true if day.nil? && month && month_asked?(year, month)

      @dates.any? do |read_year, read_month, read_day|
        (month.nil? || read_month == month) && (day.nil? || read_day == day) && (year.nil? || read_year.nil? || read_year == year)
      end
    end

    # La période qu'une demande à un outil a bornée par « from » et « to ».
    def period(source)
      asked = JSON.parse(source)
      return unless asked.is_a?(Hash) && asked['from'].present? && asked['to'].present?

      Date.iso8601(asked['from'].to_s)..Date.iso8601(asked['to'].to_s)
    rescue JSON::ParserError, Date::Error
      nil
    end

    # Un mois cité sans jour est admis s'il tombe dans une période demandée à un outil : le modèle peut dire d'un mois
    # absent du décompte qu'il n'a aucun relevé.
    def month_asked?(year, month)
      @periods.any? do |asked|
        (asked.first.year..asked.last.year).any? do |asked_year|
          (year.nil? || year == asked_year) && asked.cover?(Date.new(asked_year, month, 1)..Date.new(asked_year, month, -1))
        end
      end
    end

    # Un retard lu en minutes peut être redit en heures et minutes : « Retard estimé de 90 min », 1 h 30.
    def time_read?(hour, minute)
      @times.any? { |read_hour, read_minute| read_hour == hour && read_minute == minute } || @delays.include?((hour * 60) + minute)
    end

    def number_allowed?(value, percentage)
      number_read?(value) || (percentage && number_read?(value / 100)) ||
        ((1900..2100).cover?(value) && @dates.any? { |read_year, _| read_year == value })
    end

    def number_read?(value, margin = 0.005)
      @numbers.any? { |read| (read - value).abs < margin }
    end

    def unknown_names(rest)
      unknown = []
      rest.scan(WORD) do |word|
        before = Regexp.last_match.pre_match
        parts = word.split(/['’-]/).select { |part| part.length > 1 && part.match?(/\A[[:upper:]]/) }
        next if parts.empty? || (word != word.upcase && before.match?(SENTENCE_START))

        unknown << word unless parts.all? { |part| @words.include?(I18n.transliterate(part).downcase) }
      end
      unknown
    end
  end
end
