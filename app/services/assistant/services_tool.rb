# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit des services : les départs prévus de la page Services, avec ses filtres.
  class ServicesTool < Tool
    COUNTERS = { total: 'COUNT(*)' }.freeze
    GROUPINGS = { 'day' => 'services.date', 'month' => "to_char(services.date, 'YYYY-MM')", 'mode' => 'services.mode',
                  'station' => 'TRIM(services.origine)', 'destination' => 'TRIM(services.destination)' }.freeze
    CALENDAR_GROUPINGS = %w[day month].freeze

    description 'Compte les services, c’est-à-dire les départs prévus relevés en gare (trains, cars, tram-trains), et en donne la ' \
                'liste, comme la page Services et avec les mêmes filtres. Un service compte une fois par jour. Tous les filtres ' \
                "sont facultatifs et se cumulent. Sans group_by : le total et les #{ROWS} services relevés le plus récemment. " \
                'Avec group_by : le total de chaque groupe. « filters » redit ce que les filtres ont retenu ; « similar_stations » ' \
                "nomme d'autres gares au nom proche, qui ne sont pas comptées. Une clé « error » dit ce qu'il faut demander à " \
                "l'utilisateur."

    parameters do
      string :from, required: false, description: 'Premier jour de la période, au format AAAA-MM-JJ'
      string :to, required: false, description: 'Dernier jour de la période, inclus, au format AAAA-MM-JJ'
      string :mode, required: false, description: 'Mode de transport, par exemple Train, Car ou TramTrain'
      string :service_numbers, required: false, description: "Numéros de service : #{NUMBER_RANGES_FORMAT}"
      string :station, required: false, description: "Nom d'une gare : celle du départ ou la destination"
      string :group_by, required: false, enum: GROUPINGS.keys,
                        description: 'Regroupement du décompte : day (jour), month (mois), mode (mode de transport), ' \
                                     'station (gare de départ), destination'
      string :rank_by, required: false, enum: COUNTERS.keys.map(&:to_s),
                       description: 'Classe les groupes du plus fourni au moins fourni selon ce compteur, au lieu de les ranger ' \
                                    'dans l’ordre du calendrier : à donner pour « les jours (ou les mois) qui ont le plus de… »'
    end

    def self.available_to?(user)
      ServicePolicy.new(user, Service).index?.present?
    end

    def name
      'services'
    end

    def execute(from: nil, to: nil, mode: nil, service_numbers: nil, station: nil, group_by: nil, rank_by: nil)
      grouping = one_of(group_by, GROUPINGS.keys, 'un regroupement connu')
      first, last = period(from, to)
      applied = {}
      relation = within(Service.all, 'DATE(services.date)', first, last)
      if mode.present?
        applied[:modes] = spellings_of(mode, Service.unscoped.distinct.pluck(:mode), 'modes de transport connus')
        relation = relation.where(mode: applied[:modes])
      end
      # Filtre « Numéro de service » de la page : un numéro, une plage, ou plusieurs séparés par des points-virgules.
      if service_numbers.present?
        ranges = number_ranges(service_numbers)
        conditions = ranges.map { |range| range.one? ? 'services.numéro_service = ?' : 'services.numéro_service BETWEEN ? AND ?' }
        relation = relation.where(conditions.join(' OR '), *ranges.flatten)
      end
      # Filtre « Gare » de la page : la gare de départ ou la destination.
      if station.present?
        names = %i[origine destination].flat_map { |column| Service.unscoped.distinct.pluck(column) }.uniq
        spellings = spellings_of(station, names, 'gares connues')
        applied[:stations] = spellings.map(&:strip).uniq
        similar = similar_labels(station, names, spellings)
        applied[:similar_stations] = similar if similar.any?
        relation = relation.where('services.origine IN (:names) OR services.destination IN (:names)', names: spellings)
      end

      result = { total: relation.reorder(nil).count }
      result[:filters] = applied if applied.any?
      if grouping
        return result.merge(grouped(relation, grouping, GROUPINGS.fetch(grouping), COUNTERS,
                                    chronological: CALENDAR_GROUPINGS.include?(grouping), rank_by: rank_by))
      end

      result.merge(complete_list: result[:total] <= ROWS, services: relation.limit(ROWS).map do |service|
        { date: service.date.to_s, mode: service.mode, number: service.numéro_service, departure_time: service.horaire,
          station: service.origine&.strip, destination: service.destination&.strip }.compact
      end)
    end
  end
end
