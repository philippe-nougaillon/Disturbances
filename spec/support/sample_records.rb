# Enregistrements d'exemple pour les specs : chaque méthode crée une ligne valide et laisse
# surcharger les attributs qui comptent pour le test.
module SampleRecords
  SAMPLE_PASSWORD = 'motdepasse-de-test'

  def create_user(admin: false, **attributes)
    @sample_user_count = @sample_user_count.to_i + 1
    User.create!({ email: "utilisateur#{@sample_user_count}@example.test", password: SAMPLE_PASSWORD,
                   password_confirmation: SAMPLE_PASSWORD, nom: "Nom#{@sample_user_count}", prénom: 'Prénom',
                   admin: admin }.merge(attributes))
  end

  def create_source(gare: 'Strasbourg', sens: 'Départ', **attributes)
    @sample_source_count = @sample_source_count.to_i + 1
    Source.create!({ gare: gare, sens: sens,
                     url: "https://www.ter.sncf.com/grand-est/exemple-#{@sample_source_count}" }.merge(attributes))
  end

  # Une perturbation au départ par défaut ; le quadruplet (date, train, perturbation, information) est unique en base.
  def create_disturbance(source: nil, **attributes)
    source ||= create_source
    @sample_train_count = @sample_train_count.to_i + 1
    Disturbance.create!({ date: Date.current.to_s, train: (830_000 + @sample_train_count).to_s, sens: source.sens,
                          origine: source.gare, destination: 'Mulhouse', départ_prévu: '10:15', départ: '10:15',
                          perturbation: 'Retard estimé de 10 min', source_id: source.id }.merge(attributes))
  end

  def create_service(**attributes)
    @sample_service_count = @sample_service_count.to_i + 1
    Service.create!({ date: Date.current, numéro_service: (840_000 + @sample_service_count).to_s, horaire: '10:15',
                      origine: 'Strasbourg', destination: 'Mulhouse', mode: 'Train' }.merge(attributes))
  end
end
