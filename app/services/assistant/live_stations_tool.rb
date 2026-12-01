# frozen_string_literal: true

module Assistant
  # Ce que l'assistant lit de la page Gares en direct : la dernière perturbation du jour de chaque gare suivie par l'application.
  class LiveStationsTool < Tool
    description "Donne l'état du jour des gares que l'application surveille, comme la page Gares en direct : pour chaque gare et " \
                'chaque sens (Départ ou Arrivée), la dernière perturbation relevée aujourd’hui. « disturbed » liste les gares ' \
                'perturbées avec cette perturbation, « quiet_stations » les gares sans aucune perturbation aujourd’hui. ' \
                "Une clé « error » dit ce qu'il faut demander à l'utilisateur."

    parameters do
      string :station, required: false, description: "Nom d'une gare surveillée, pour ne lire que la sienne"
      boolean :my_stations_only, required: false,
                                 description: "true pour ne garder que les gares que l'utilisateur suit (« mes gares »)"
    end

    def name
      'live_stations'
    end

    def execute(station: nil, my_stations_only: nil)
      sources = flag(my_stations_only) ? @user.sources : Source.all
      sources = sources.where(gare: spellings_of(station, Source.unscoped.distinct.pluck(:gare), 'gares surveillées')) if station.present?
      sources = sources.to_a
      raise Refusal, "L'utilisateur ne suit aucune gare : « mes gares » ne désigne rien pour lui." if flag(my_stations_only) && sources.empty?

      # Par la méthode du modèle que la page appelle, pour lire exactement la même perturbation qu'elle.
      latest = sources.to_h { |source| [source, source.last_disturbance] }.compact
      quiet = sources.map { |source| source.gare.to_s.strip }.uniq - latest.keys.map { |source| source.gare.to_s.strip }
      { date: Date.current.to_s, watched: sources.size, disturbed: latest.map { |source, disturbance| line(source, disturbance) },
        quiet_stations: quiet }
    end

    private

    def line(source, disturbance)
      departure = disturbance.sens == 'Départ'
      { station: source.gare.to_s.strip, direction: source.sens, train: disturbance.train,
        (departure ? :destination : :coming_from) => (departure ? disturbance.destination : disturbance.provenance)&.strip,
        disturbance: disturbance.perturbation, information: disturbance.information,
        collected_at: timestamp(disturbance.created_at) }.compact
    end
  end
end
