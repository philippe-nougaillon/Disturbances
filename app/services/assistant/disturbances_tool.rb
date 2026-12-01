# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit des perturbations : la liste de la page Perturbations, avec ses filtres.
  class DisturbancesTool < Tool
    include DisturbanceFiltering

    # Nature demandée => texte cherché dans le libellé, comme le fait la liste déroulante « Perturbation ».
    KINDS = { 'Supprimé' => 'Supprimé', 'Retard' => 'Retard', 'Modifié' => 'Modifié', 'Arrêt supplémentaire' => 'Arrêt',
              'Autocars de remplacement' => 'Autocars de remplacement' }.freeze

    description 'Compte les perturbations relevées en gare (retards, suppressions, modifications, arrêts supplémentaires) et en ' \
                'donne la liste, comme la page Perturbations et avec les mêmes filtres. Tous les filtres sont facultatifs et se ' \
                'cumulent. « total » compte les relevés ; « trains » compte les trains différents, un train comptant une fois par ' \
                "jour de circulation. Sans group_by : les compteurs et les #{ROWS} relevés les plus récents. Avec group_by : les " \
                'compteurs de chaque groupe. « filters » redit ce que les filtres ont retenu (écritures de la gare, information, ' \
                "filtre enregistré, gares suivies) ; « similar_stations » nomme d'autres gares au nom proche, qui ne sont pas " \
                "comptées. Une clé « error » dit ce qu'il faut demander à l'utilisateur."

    parameters do
      string :from, required: false,
                    description: 'Premier jour de la période, au format AAAA-MM-JJ : le jour où la perturbation a été relevée'
      string :to, required: false, description: 'Dernier jour de la période, inclus, au format AAAA-MM-JJ'
      string :station, required: false,
                       description: "Nom d'une gare : celle du relevé, la destination du train ou sa provenance"
      string :trains, required: false, description: "Numéros de train : #{NUMBER_RANGES_FORMAT}"
      string :kind, required: false, enum: KINDS.keys, description: 'Nature de la perturbation'
      integer :min_delay, required: false,
                          description: 'Retard minimal, en minutes : ne garde que les retards estimés à ce nombre de minutes ou plus'
      integer :exact_delay, required: false, description: 'Retard estimé à ce nombre de minutes exactement'
      string :information, required: false,
                           description: 'Cause annoncée de la perturbation, par exemple « Régulation du trafic » ; un mot suffit ' \
                                        "s'il ne désigne qu'une seule cause"
      string :saved_filter, required: false, description: "Nom d'un filtre de trains que l'utilisateur a enregistré"
      boolean :my_stations_only, required: false,
                                 description: "true pour ne garder que les gares que l'utilisateur suit (« mes gares »)"
      boolean :include_duplicates, required: false,
                                   description: 'true pour compter aussi les doublons écartés ; seulement si on les demande'
      string :group_by, required: false, enum: GROUPINGS.keys,
                        description: 'Regroupement du décompte : day (jour de circulation), month (mois), station (gare du relevé), ' \
                                     'disturbance (libellé de la perturbation), information (cause annoncée), train (numéro de train)'
      string :rank_by, required: false, enum: COUNTERS.keys.map(&:to_s),
                       description: 'Classe les groupes du plus fourni au moins fourni selon ce compteur, au lieu de les ranger ' \
                                    'dans l’ordre du calendrier : à donner pour « les jours (ou les mois) qui ont le plus de… »'
    end

    def self.available_to?(user)
      DisturbancePolicy.new(user, Disturbance).index?.present?
    end

    def name
      'disturbances'
    end

    def execute(from: nil, to: nil, station: nil, trains: nil, kind: nil, min_delay: nil, exact_delay: nil, information: nil,
                saved_filter: nil, my_stations_only: nil, include_duplicates: nil, group_by: nil, rank_by: nil)
      grouping = one_of(group_by, GROUPINGS.keys, 'un regroupement connu')
      first, last = period(from, to)
      applied = {}
      relation = flag(include_duplicates) ? Disturbance.all : Disturbance.kept
      relation = at_my_stations(relation, flag(my_stations_only), applied)
      # Comme la page : le jour du relevé est lu sur created_at, tel qu'il est enregistré.
      relation = within(relation, 'DATE(disturbances.created_at)', first, last)
      relation = at_station(relation, station, applied)
      relation = with_trains(relation, trains)
      if kind.present?
        searched = KINDS.find { |label, _| key(label) == key(kind) }&.last
        raise Refusal, "« #{kind} » n'est pas une nature de perturbation connue : #{KINDS.keys.to_sentence}." unless searched

        relation = relation.where('disturbances.perturbation LIKE ?', "%#{searched}%")
      end
      # « Retard > N min » de la page garde les retards de N minutes ou plus : le premier nombre du libellé est comparé à N.
      if min_delay.present?
        relation = relation.where("(regexp_match(disturbances.perturbation, '\\d+'))[1]::int >= ?",
                                  whole_number(min_delay, 'le retard minimal se donne en minutes'))
      end
      if exact_delay.present?
        relation = relation.where('disturbances.perturbation LIKE ?',
                                  "%Retard estimé de #{whole_number(exact_delay, 'le retard se donne en minutes')} min%")
      end
      relation = with_information(relation, information, applied)
      relation = with_saved_filter(relation, saved_filter, applied)

      result = counts(relation)
      result[:filters] = applied if applied.any?
      if grouping
        return result.merge(grouped(relation, grouping, GROUPINGS.fetch(grouping), COUNTERS,
                                    chronological: CALENDAR_GROUPINGS.include?(grouping), rank_by: rank_by))
      end

      result.merge(complete_list: result[:total] <= ROWS, disturbances: relation.select(*ROW_COLUMNS).limit(ROWS).map { |line| row(line) })
    end
  end
end
