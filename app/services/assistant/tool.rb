# frozen_string_literal: true

module Assistant
  # Socle des outils de l'assistant : l'utilisateur qui pose la question, les refus que le modèle doit lui renvoyer,
  # et la lecture de ce que les outils partagent (jours, libellés, plages de numéros, décomptes par groupe).
  class Tool < RubyLLM::Tool
    class Refusal < StandardError; end

    ALREADY_ASKED = 'Cette demande a déjà reçu sa réponse dans cette conversation, elle ne changera pas. Réponds à ' \
                    "l'utilisateur avec ce que tu as lu, ou dis-lui que tu n'as rien trouvé."
    NOT_ALLOWED = "Le rôle de l'utilisateur ne lui ouvre pas cette information."
    # Jamais plus de lignes ni de groupes que cela dans un résultat : le reste se compte, il ne se liste pas.
    ROWS = 20
    GROUPS = 60
    SUGGESTIONS = 10
    NUMBER_RANGES = /\A\s*[[:alnum:]]+(\s*-\s*[[:alnum:]]+)?(\s*;\s*[[:alnum:]]+(\s*-\s*[[:alnum:]]+)?)*\s*;?\s*\z/
    NUMBER_RANGES_FORMAT = 'un numéro (835017), une plage (835001-835099) ou une liste séparée par des points-virgules ' \
                           '(86381;835005-835010)'

    # Un outil n'est proposé au modèle que si la page qu'il reprend est ouverte à l'utilisateur.
    def self.available_to?(_user)
      true
    end

    def initialize(user)
      super()
      @user = user
    end

    def call(tool_call: nil, **request)
      raise Refusal, NOT_ALLOWED unless self.class.available_to?(@user)
      return { already_asked: ALREADY_ASKED } if (@requests ||= []).include?(request)

      @requests << request
      super
    rescue Refusal => e
      { error: e.message }
    end

    private

    def day(text)
      Date.iso8601(text.to_s.strip) if text.present?
    rescue Date::Error
      raise Refusal, "La date « #{text} » est illisible : le format attendu est AAAA-MM-JJ."
    end

    # Les deux bornes d'une période ; l'une ou l'autre peut manquer.
    def period(from, to)
      first = day(from)
      last = day(to)
      raise Refusal, "La période est à l'envers : elle commence le #{first} et finit le #{last}." if first && last && first > last

      [first, last]
    end

    # Ne garde que les lignes dont le jour, donné par une expression SQL, tombe dans la période.
    def within(relation, expression, first, last)
      if first && last then relation.where("#{expression} BETWEEN ? AND ?", first, last)
      elsif first then relation.where("#{expression} >= ?", first)
      elsif last then relation.where("#{expression} <= ?", last)
      else relation
      end
    end

    def flag(value)
      ActiveModel::Type::Boolean.new.cast(value) || false
    end

    def whole_number(value, what)
      number = Float(value.to_s.strip)
      raise ArgumentError unless number == number.to_i

      number.to_i
    rescue ArgumentError, FloatDomainError
      raise Refusal, "« #{value} » n'est pas un nombre entier : #{what}."
    end

    def one_of(value, choices, what)
      return if value.blank?
      return value.to_s if choices.include?(value.to_s)

      raise Refusal, "« #{value} » n'est pas #{what} : #{choices.to_sentence(last_word_connector: ' ou ', two_words_connector: ' ou ')}."
    end

    def timestamp(time)
      time&.in_time_zone&.strftime('%Y-%m-%d %H:%M')
    end

    # Clé de comparaison d'un libellé : sans accents, sans casse, sans ponctuation.
    def key(label)
      I18n.transliterate(label.to_s).downcase.gsub(/[^a-z0-9]+/, ' ').strip
    end

    # Les écritures enregistrées que le texte désigne parmi les libellés connus. Deux écritures qui ne diffèrent que par
    # la casse, les accents ou la ponctuation valent le même libellé ; un texte partiel passe s'il n'en désigne qu'un.
    def spellings_of(text, labels, many)
      known = labels.compact.group_by { |label| key(label) }.except('')
      wanted = key(text)
      return known[wanted] if known.key?(wanted)

      found = wanted.empty? ? {} : known.select { |spelled, _| spelled.include?(wanted) }
      return found.values.first if found.one?
      raise Refusal, "Plusieurs #{many} correspondent à « #{text} » : #{listing(found)}. Demandez à l'utilisateur de préciser." if found.any?

      close = known.select { |spelled, _| (spelled.split & wanted.split).any? { |word| word.length > 3 } }
      raise Refusal, "« #{text} » est introuvable parmi les #{many}.#{" Écritures approchantes : #{listing(close)}." if close.any?}"
    end

    # Les libellés au nom proche de ceux qui ont été retenus, pour que le modèle puisse les signaler.
    def similar_labels(text, labels, kept)
      wanted = key(text)
      return [] if wanted.empty?

      similar = labels.compact.group_by { |label| key(label) }.select { |spelled, _| spelled.include?(wanted) }
      (similar.values.map { |spellings| spellings.first.strip } - kept.map(&:strip)).uniq.sort.first(SUGGESTIONS)
    end

    def listing(spellings)
      names = spellings.values.map { |written| written.first.strip }.uniq.sort
      names.first(SUGGESTIONS).to_sentence + (names.size > SUGGESTIONS ? ', entre autres' : '')
    end

    # Numéros écrits comme dans les filtres des listes ; chaque élément est un numéro seul ou les deux bornes d'une plage.
    def number_ranges(text)
      unless text.to_s.match?(NUMBER_RANGES)
        raise Refusal, "Les numéros « #{text} » sont illisibles : le format attendu est #{NUMBER_RANGES_FORMAT}."
      end

      text.to_s.split(';').map(&:strip).reject(&:empty?).map { |part| part.split('-').map(&:strip) }
    end

    # Décompte par groupe, fait en SQL. Les groupes d'un calendrier (jour, mois) sont rendus dans l'ordre du temps, les
    # plus récents quand la limite est dépassée ; les autres, ou tous si un classement est demandé, du plus fourni au
    # moins fourni. Une liste coupée le dit, pour que le modèle ne classe pas un morceau en croyant classer le tout.
    def grouped(relation, grouping, expression, counters, chronological:, rank_by: nil)
      name = grouping.to_sym
      counter = (one_of(rank_by, counters.keys.map(&:to_s), 'un classement connu') || counters.keys.first).to_sym
      groups = relation.reorder(nil).group(Arel.sql(expression))
                       .pluck(Arel.sql(expression), *counters.values.map { |sql| Arel.sql(sql) })
                       .map { |label, *counts| { name => label.to_s.strip.presence || 'Non renseigné' }.merge(counters.keys.zip(counts).to_h) }
      result = { grouped_by: grouping, groups_total: groups.size, complete_list: groups.size <= GROUPS }
      if chronological && rank_by.blank?
        result[:groups] = groups.sort_by { |group| group[name] }.last(GROUPS)
        if groups.size > GROUPS
          result[:warning] = "Seuls les #{GROUPS} groupes les plus récents sont donnés, sur #{groups.size}. Pour trouver les plus " \
                             'fournis, redemande avec rank_by ; pour tout lire, réduis la période ou regroupe par mois.'
        end
      else
        result[:groups] = groups.sort_by { |group| [-group[counter], group[name]] }.first(GROUPS)
        result[:warning] = "Seuls les #{GROUPS} groupes les plus fournis sont donnés, sur #{groups.size}." if groups.size > GROUPS
      end
      result
    end
  end
end
