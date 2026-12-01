# frozen_string_literal: true

module Assistant
  # Ce que les pages Perturbations et Suppressions ont en commun : les mêmes filtres, appliqués à une relation de
  # perturbations, les mêmes compteurs et la même ligne de résultat.
  module DisturbanceFiltering
    ROW_COLUMNS = %i[id created_at date origine sens train destination provenance départ_prévu départ_réel arrivée_prévue
                     arrivée_réelle voie perturbation information discarded_at].freeze
    # Un train compte une fois par jour de circulation, quel que soit le nombre de relevés qui le concernent.
    COUNTERS = { total: 'COUNT(*)', trains: 'COUNT(DISTINCT (disturbances.date, disturbances.train))' }.freeze
    GROUPINGS = { 'day' => 'disturbances.date', 'month' => 'substr(disturbances.date, 1, 7)', 'station' => 'TRIM(disturbances.origine)',
                  'disturbance' => 'disturbances.perturbation', 'information' => 'disturbances.information',
                  'train' => 'disturbances.train' }.freeze
    CALENDAR_GROUPINGS = %w[day month].freeze

    private

    # « Que mes gares ? » : les perturbations relevées dans les gares que l'utilisateur suit.
    def at_my_stations(relation, only, applied)
      return relation unless only

      sources = @user.sources.to_a
      raise Tool::Refusal, "L'utilisateur ne suit aucune gare : « mes gares » ne désigne rien pour lui." if sources.empty?

      applied[:my_stations] = sources.map { |source| "#{source.gare.to_s.strip} (#{source.sens})" }
      relation.where(source_id: sources.map(&:id))
    end

    # Filtre « Gare » des listes : la gare du relevé, la destination ou la provenance du train.
    def at_station(relation, station, applied)
      return relation if station.blank?

      spellings = spellings_of(station, station_names, 'gares connues')
      applied[:stations] = spellings.map(&:strip).uniq
      similar = similar_labels(station, station_names, spellings)
      applied[:similar_stations] = similar if similar.any?
      relation.where('disturbances.origine IN (:names) OR disturbances.destination IN (:names) OR disturbances.provenance IN (:names)',
                     names: spellings)
    end

    def station_names
      @station_names ||= %i[origine destination provenance].flat_map { |column| Disturbance.unscoped.distinct.pluck(column) }.uniq
    end

    # Filtre « Train(s) » des listes, par la méthode du modèle que la page Perturbations appelle.
    def with_trains(relation, trains)
      return relation if trains.blank?

      number_ranges(trains)
      relation.filter_by_trains(trains.to_s)
    end

    # Filtre « Information » des listes : le libellé exact, retrouvé à partir de ce que le modèle en a écrit.
    def with_information(relation, information, applied)
      return relation if information.blank?

      labels = Disturbance.unscoped.where.not(information: nil).distinct.pluck(:information)
      spellings = spellings_of(information, labels, 'informations connues')
      applied[:information] = spellings.map(&:strip).uniq
      relation.where(information: spellings)
    end

    # Filtre « Filtres » des listes : un filtre enregistré par l'utilisateur lui-même, jamais celui d'un autre.
    def with_saved_filter(relation, name, applied)
      return relation if name.blank?

      filters = @user.filters.to_a
      raise Tool::Refusal, "L'utilisateur n'a enregistré aucun filtre." if filters.empty?

      names = spellings_of(name, filters.map(&:name), "filtres enregistrés par l'utilisateur")
      found = filters.select { |filter| names.include?(filter.name) }
      raise Tool::Refusal, "Plusieurs filtres de l'utilisateur s'appellent « #{found.first.name} »." if found.many?

      filter = found.first
      unless filter.trains.to_s.match?(Tool::NUMBER_RANGES)
        raise Tool::Refusal, "Le filtre « #{filter.name} » ne contient pas de numéros de train lisibles (« #{filter.trains} »)."
      end

      applied[:saved_filter] = { name: filter.name, trains: filter.trains }
      relation.filter_by_trains(filter.trains)
    end

    def counts(relation)
      COUNTERS.keys.zip(relation.reorder(nil).pick(*COUNTERS.values.map { |sql| Arel.sql(sql) })).to_h
    end

    def row(disturbance)
      departure = disturbance.sens == 'Départ'
      { id: disturbance.id, collected_at: timestamp(disturbance.created_at), date: disturbance.date,
        station: disturbance.origine&.strip, direction: disturbance.sens, train: disturbance.train,
        (departure ? :destination : :coming_from) => (departure ? disturbance.destination : disturbance.provenance)&.strip,
        scheduled_time: departure ? disturbance.départ_prévu : disturbance.arrivée_prévue,
        actual_time: departure ? disturbance.départ_réel : disturbance.arrivée_réelle,
        platform: disturbance.voie&.strip.presence, disturbance: disturbance.perturbation, information: disturbance.information,
        duplicate: (true if disturbance.discarded?) }.compact
    end
  end
end
