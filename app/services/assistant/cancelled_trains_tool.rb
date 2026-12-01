# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit des trains supprimés : la liste de la page Suppressions, avec ses filtres.
  class CancelledTrainsTool < Tool
    include DisturbanceFiltering

    CANCELLED_GROUPINGS = GROUPINGS.except('disturbance').freeze

    description 'Compte les trains supprimés et en donne la liste, comme la page Suppressions et avec les mêmes filtres. Tous les ' \
                'filtres sont facultatifs et se cumulent. La période porte sur le jour de circulation du train. « total » compte ' \
                'les relevés de suppression ; « trains » compte les trains supprimés différents, un train comptant une fois par ' \
                "jour de circulation. Sans group_by : les compteurs et les #{ROWS} suppressions les plus récentes. Avec group_by : " \
                'les compteurs de chaque groupe. « filters » redit ce que les filtres ont retenu ; « similar_stations » nomme ' \
                "d'autres gares au nom proche, qui ne sont pas comptées. Une clé « error » dit ce qu'il faut demander à l'utilisateur."

    parameters do
      string :from, required: false, description: 'Premier jour de circulation de la période, au format AAAA-MM-JJ'
      string :to, required: false, description: 'Dernier jour de circulation de la période, inclus, au format AAAA-MM-JJ'
      string :station, required: false,
                       description: "Nom d'une gare : celle du relevé, la destination du train ou sa provenance"
      string :trains, required: false, description: "Numéros de train : #{NUMBER_RANGES_FORMAT}"
      string :information, required: false,
                           description: 'Cause annoncée de la suppression, par exemple « Défaillance de matériel » ; un mot suffit ' \
                                        "s'il ne désigne qu'une seule cause"
      string :saved_filter, required: false, description: "Nom d'un filtre de trains que l'utilisateur a enregistré"
      boolean :my_stations_only, required: false,
                                 description: "true pour ne garder que les gares que l'utilisateur suit (« mes gares »)"
      string :group_by, required: false, enum: CANCELLED_GROUPINGS.keys,
                        description: 'Regroupement du décompte : day (jour de circulation), month (mois), station (gare du relevé), ' \
                                     'information (cause annoncée), train (numéro de train)'
      string :rank_by, required: false, enum: COUNTERS.keys.map(&:to_s),
                       description: 'Classe les groupes du plus fourni au moins fourni selon ce compteur, au lieu de les ranger ' \
                                    'dans l’ordre du calendrier : à donner pour « les jours (ou les mois) qui ont le plus de… »'
    end

    def name
      'cancelled_trains'
    end

    def execute(from: nil, to: nil, station: nil, trains: nil, information: nil, saved_filter: nil, my_stations_only: nil, group_by: nil,
                rank_by: nil)
      grouping = one_of(group_by, CANCELLED_GROUPINGS.keys, 'un regroupement connu')
      first, last = period(from, to)
      applied = {}
      # Les libellés que la page retient : un train supprimé puis remplacé par un autocar n'en fait pas partie.
      relation = Disturbance.kept.where(perturbation: %w[Supprimé Supprimés])
      relation = at_my_stations(relation, flag(my_stations_only), applied)
      # Comme la page : la colonne date, un texte AAAA-MM-JJ, porte le jour de circulation.
      relation = within(relation, 'disturbances.date', first&.to_s, last&.to_s)
      relation = at_station(relation, station, applied)
      relation = with_trains(relation, trains)
      relation = with_information(relation, information, applied)
      relation = with_saved_filter(relation, saved_filter, applied)

      result = counts(relation)
      result[:filters] = applied if applied.any?
      if grouping
        return result.merge(grouped(relation, grouping, CANCELLED_GROUPINGS.fetch(grouping), COUNTERS,
                                    chronological: CALENDAR_GROUPINGS.include?(grouping), rank_by: rank_by))
      end

      latest = relation.select(*ROW_COLUMNS).reorder(Arel.sql('disturbances.date DESC, disturbances.created_at DESC')).limit(ROWS)
      result.merge(complete_list: result[:total] <= ROWS, cancelled_trains: latest.map { |line| row(line) })
    end
  end
end
