# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit de la page Sources, réservée aux administrateurs : les pages surveillées et leur dernière collecte.
  class SourcesTool < Tool
    SOURCES = 100

    description "Donne les sources, c'est-à-dire les pages de gare que l'application collecte (page Sources, réservée aux " \
                'administrateurs) : gare, sens (Départ ou Arrivée), dernière collecte, minutes écoulées depuis, et utilisateurs ' \
                'qui suivent la source. « late » vaut true quand la dernière collecte date de dix minutes ou plus, ou manque. ' \
                "L'adresse collectée n'est donnée que si une gare est demandée. Une clé « error » dit ce qu'il faut demander à " \
                "l'utilisateur."

    parameters do
      string :station, required: false, description: "Nom d'une gare, pour ne lire que ses sources"
      boolean :late_only, required: false, description: 'true pour ne garder que les sources dont la collecte est en retard'
    end

    def self.available_to?(user)
      SourcePolicy.new(user, Source).index?.present?
    end

    def name
      'sources'
    end

    def execute(station: nil, late_only: nil)
      sources = Source.includes(:users)
      sources = sources.where(gare: spellings_of(station, Source.unscoped.distinct.pluck(:gare), 'gares des sources')) if station.present?
      now = Time.current
      lines = sources.map { |source| line(source, now, with_url: station.present?) }
      lines = lines.select { |source| source[:late] } if flag(late_only)
      { total: lines.size, complete_list: lines.size <= SOURCES, sources: lines.first(SOURCES) }
    end

    private

    def line(source, now, with_url:)
      elapsed = source.collected_at && (now - source.collected_at)
      # Dix minutes : le seuil au-delà duquel la page Sources colore la dernière collecte en rouge.
      { station: source.gare.to_s.strip, direction: source.sens, last_collected_at: timestamp(source.collected_at),
        minutes_since_collection: elapsed && (elapsed / 60).floor, late: elapsed.nil? || elapsed >= 10.minutes,
        followed_by: source.users.map { |user| user.nom_prénom.strip }.presence, url: (source.url if with_url) }.compact
    end
  end
end
