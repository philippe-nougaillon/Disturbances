require 'rails_helper'
require_relative '../support/sample_records'

# Filtres des listes (perturbations, services, suppressions, statistiques, audits) et exports XLS.
RSpec.describe 'Filtres des listes', type: :request do
  include Devise::Test::IntegrationHelpers
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords

  let(:member) { create_user }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ') }
  let(:saverne) { create_source(gare: 'Saverne', sens: 'Arrivée') }

  before { sign_in member }

  # Numéros de train affichés dans les lignes du tableau (et non dans le champ de recherche).
  def listed_trains
    response.body.scan(%r{<td>\s*<p>\s*(\d{5,6})\s*</p>\s*</td>}).flatten
  end

  def exported_rows
    Spreadsheet.open(StringIO.new(response.body)).worksheet(0).rows.map { |row| row.to_a.map(&:to_s) }
  end

  describe 'perturbations' do
    it 'liste les perturbations gardées, de la plus récente à la plus ancienne, sans les doublons écartés' do
      create_disturbance(source: strasbourg, train: '835001', created_at: 3.hours.ago)
      create_disturbance(source: strasbourg, train: '835002', created_at: 1.hour.ago)
      create_disturbance(source: strasbourg, train: '835003', created_at: 2.hours.ago).discard

      get disturbances_path
      expect(response).to have_http_status(:ok)
      expect(listed_trains).to eq %w[835002 835001]

      get disturbances_path(doublons: true)
      expect(listed_trains).to eq %w[835002 835003 835001]
    end

    it 'filtre sur la période de collecte quand « du » et « au » sont donnés tous les deux' do
      create_disturbance(source: strasbourg, train: '835001', created_at: Time.zone.local(2026, 10, 14, 12))
      create_disturbance(source: strasbourg, train: '835002', created_at: Time.zone.local(2026, 10, 15, 12))
      create_disturbance(source: strasbourg, train: '835003', created_at: Time.zone.local(2026, 10, 16, 12))
      create_disturbance(source: strasbourg, train: '835004', created_at: Time.zone.local(2026, 10, 17, 12))

      get disturbances_path(du: '2026-10-15', au: '2026-10-16')
      expect(listed_trains).to match_array %w[835002 835003]

      get disturbances_path(du: '2026-10-15')
      expect(listed_trains.size).to eq 4
    end

    it "filtre sur la gare : origine, destination ou provenance" do
      create_disturbance(source: strasbourg, train: '835001', destination: 'Mulhouse')
      create_disturbance(source: strasbourg, train: '835002', destination: 'Colmar')
      create_disturbance(source: saverne, train: '835003', provenance: 'Colmar', destination: nil)
      create_disturbance(source: saverne, train: '835004', provenance: 'Nancy', destination: nil)

      get disturbances_path(gare: 'Colmar')
      expect(listed_trains).to match_array %w[835002 835003]

      get disturbances_path(gare: 'Saverne')
      expect(listed_trains).to match_array %w[835003 835004]
    end

    it 'filtre sur un train, une plage de trains ou une liste séparée par des points-virgules' do
      %w[835001 835005 835010 86381 839553].each { |train| create_disturbance(source: strasbourg, train: train) }

      get disturbances_path(train: '835005')
      expect(listed_trains).to eq %w[835005]

      get disturbances_path(train: '835001-835005')
      expect(listed_trains).to match_array %w[835001 835005]

      get disturbances_path(train: '86381; 835005-835010 ;839553')
      expect(listed_trains).to match_array %w[86381 835005 835010 839553]
    end

    it 'filtre sur la perturbation, et sur un retard minimal avec « Retard > N min »' do
      create_disturbance(source: strasbourg, train: '835001', perturbation: 'Supprimé')
      create_disturbance(source: strasbourg, train: '835002', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835003', perturbation: 'Retard estimé de 30 min')
      create_disturbance(source: strasbourg, train: '835004', perturbation: 'Retard estimé de 100 min')
      create_disturbance(source: strasbourg, train: '835005', perturbation: 'Modifié')

      get disturbances_path(perturbation: 'Supprimé')
      expect(listed_trains).to eq %w[835001]

      get disturbances_path(perturbation: 'Retard estimé de 10 min')
      expect(listed_trains).to eq %w[835002]

      get disturbances_path(perturbation: 'Retard')
      expect(listed_trains).to match_array %w[835002 835003 835004]

      get disturbances_path(perturbation: 'Retard > 30 min')
      expect(listed_trains).to match_array %w[835003 835004]
    end

    it "filtre sur l'information exacte" do
      create_disturbance(source: strasbourg, train: '835001', information: 'Régulation du trafic')
      create_disturbance(source: strasbourg, train: '835002', information: 'Régulation du trafic ferroviaire')
      create_disturbance(source: strasbourg, train: '835003', information: nil)

      get disturbances_path(information: 'Régulation du trafic')
      expect(listed_trains).to eq %w[835001]
    end

    it "applique un filtre enregistré de l'utilisateur, pas celui d'un autre" do
      %w[835001 835002 835003].each { |train| create_disturbance(source: strasbourg, train: train) }
      own = Filter.create!(user: member, name: 'Mes trains', trains: '835001;835003')
      foreign = Filter.create!(user: create_user, name: 'Pas les miens', trains: '835002')

      get disturbances_path(filter_id: own.id)
      expect(listed_trains).to match_array %w[835001 835003]
      expect(response.body).to include('Mes trains')
      expect(response.body).not_to include('Pas les miens')

      get disturbances_path(filter_id: foreign.id)
      expect(listed_trains.size).to eq 3
    end

    it "se limite aux gares de l'utilisateur avec « Que mes gares ? »" do
      create_disturbance(source: strasbourg, train: '835001')
      create_disturbance(source: saverne, train: '835002')
      member.sources << saverne

      get disturbances_path(source: true)
      expect(listed_trains).to eq %w[835002]

      member.sources.clear
      get disturbances_path(source: true)
      expect(listed_trains).to be_empty
    end

    it 'cumule les filtres' do
      create_disturbance(source: strasbourg, train: '835001', perturbation: 'Retard estimé de 20 min', created_at: Time.zone.local(2026, 10, 15, 9))
      create_disturbance(source: strasbourg, train: '835002', perturbation: 'Retard estimé de 5 min', created_at: Time.zone.local(2026, 10, 15, 9))
      create_disturbance(source: saverne, train: '835003', perturbation: 'Retard estimé de 20 min', created_at: Time.zone.local(2026, 10, 15, 9))
      create_disturbance(source: strasbourg, train: '835004', perturbation: 'Retard estimé de 20 min', created_at: Time.zone.local(2026, 10, 18, 9))

      get disturbances_path(du: '2026-10-15', au: '2026-10-15', gare: 'Strasbourg', perturbation: 'Retard > 15 min', train: '835000-835099')
      expect(listed_trains).to eq %w[835001]
    end

    it 'pagine par 25' do
      26.times { |n| create_disturbance(source: strasbourg, train: (835_100 + n).to_s, created_at: n.minutes.ago) }

      get disturbances_path
      expect(listed_trains.size).to eq 25
      expect(response.body.gsub('&nbsp;', ' ')).to include('1 à 25</strong> sur <strong>26</strong>')

      get disturbances_path(page: 2)
      expect(listed_trains).to eq %w[835125]
    end

    it 'propose dans les listes déroulantes les gares, les informations et les filtres connus' do
      create_disturbance(source: strasbourg, train: '835001', information: 'Régulation du trafic')
      Filter.create!(user: member, name: 'Mes trains', trains: '835001')
      [Gare, Train, Info].each(&:refresh)

      get disturbances_path
      expect(response.body).to include('<option value="Strasbourg">Strasbourg</option>',
                                       '<option value="Régulation du trafic">Régulation du trafic</option>',
                                       '<option value="Retard &gt; 15 min">Retard &gt; 15 min</option>', 'Mes trains')
    end

    it 'exporte la sélection en XLS, avec la charge utile sur demande' do
      create_disturbance(source: strasbourg, train: '835001', information: 'Régulation du trafic',
                         information_payload: [{ 'events' => [{ 'description' => 'Régulation du trafic' }] }])
      create_disturbance(source: saverne, train: '835002', provenance: 'Nancy', destination: nil)

      get disturbances_path(format: :xls, gare: 'Strasbourg')
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq 'application/xls'
      expect(response.headers['Content-Disposition']).to include('perturbations.xls')
      rows = exported_rows
      expect(rows.size).to eq 2
      expect(rows[0]).to include('id', 'date', 'origine', 'train', 'perturbation', 'information', 'information_payload', 'created_at')
      expect(rows[1]).to include('Strasbourg', '835001', 'Retard estimé de 10 min', 'Régulation du trafic')
      expect(rows[1].join).not_to include('events')

      get disturbances_path(format: :xls, gare: 'Strasbourg', with_payload: true)
      expect(exported_rows[1]).to include('[{"events"=>[{"description"=>"Régulation du trafic"}]}]')
    end
  end

  describe 'services' do
    before do
      create_service(numéro_service: '835001', date: Date.new(2026, 10, 15), mode: 'Train', origine: 'Strasbourg', destination: 'Mulhouse')
      create_service(numéro_service: '835002', date: Date.new(2026, 10, 16), mode: 'Train', origine: 'Saverne', destination: 'Strasbourg')
      create_service(numéro_service: '44125', date: Date.new(2026, 10, 16), mode: 'Car', origine: 'Colmar', destination: 'Munster')
      create_service(numéro_service: '835010', date: Date.new(2026, 10, 17), mode: 'TramTrain', origine: 'Mulhouse', destination: 'Thann')
    end

    def listed_services
      response.body.scan(%r{<td>\s*<p>\s*(\d{5,6})\s*</p>\s*</td>}).flatten
    end

    it 'liste tous les services sans filtre' do
      get services_path
      expect(response).to have_http_status(:ok)
      expect(listed_services).to match_array %w[835001 835002 44125 835010]
      expect(response.body).to include('15/10/2026', 'TramTrain', 'Munster')
    end

    it 'filtre sur la période, le mode, le numéro de service et la gare' do
      get services_path(du: '2026-10-16', au: '2026-10-16')
      expect(listed_services).to match_array %w[835002 44125]

      get services_path(mode: 'Car')
      expect(listed_services).to eq %w[44125]

      get services_path(num_service: '835001-835005;44125')
      expect(listed_services).to match_array %w[835001 835002 44125]

      get services_path(gare: 'Strasbourg')
      expect(listed_services).to match_array %w[835001 835002]

      get services_path(du: '2026-10-15', au: '2026-10-17', mode: 'Train', gare: 'Strasbourg', num_service: '835002')
      expect(listed_services).to eq %w[835002]
    end

    it 'exporte la sélection en XLS' do
      get services_path(format: :xls, mode: 'Car')
      expect(response.media_type).to eq 'application/xls'
      rows = exported_rows
      expect(rows[0]).to eq %w[id date horaire mode numéro_service origine destination created_at]
      expect(rows.size).to eq 2
      expect(rows[1]).to include('2026-10-16', '10:15', 'Car', '44125', 'Colmar', 'Munster')
    end
  end

  describe 'suppressions' do
    before do
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', information: 'Régulation du trafic')
      create_disturbance(source: saverne, train: '835002', date: '2026-10-16', perturbation: 'Supprimé', provenance: 'Nancy', destination: nil)
      create_disturbance(source: strasbourg, train: '835003', date: '2026-10-16', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835004', date: '2026-10-17', perturbation: 'Supprimé').discard
    end

    it 'ne liste que les trains supprimés gardés, regroupés par jour' do
      get cancelled_path
      expect(response).to have_http_status(:ok)
      expect(listed_trains).to eq %w[835002 835001]
      expect(response.body).to include('vendredi 16 octobre 2026', 'jeudi 15 octobre 2026', 'Supprimé', ': Régulation du trafic')
    end

    it 'filtre sur le jour, la période, la gare, le train, l’information, les filtres et les gares de l’utilisateur' do
      get cancelled_path(date: '2026-10-16')
      expect(listed_trains).to eq %w[835002]

      get cancelled_path(date: '2026-10-15', date_fin: '2026-10-16')
      expect(listed_trains).to match_array %w[835001 835002]

      get cancelled_path(gare: 'Nancy')
      expect(listed_trains).to eq %w[835002]

      get cancelled_path(train: '835001-835001;835009')
      expect(listed_trains).to eq %w[835001]

      get cancelled_path(information: 'Régulation du trafic')
      expect(listed_trains).to eq %w[835001]

      own = Filter.create!(user: member, name: 'Mes trains', trains: '835002')
      get cancelled_path(filter_id: own.id)
      expect(listed_trains).to eq %w[835002]

      get cancelled_path(source: true)
      expect(listed_trains).to be_empty
      member.sources << strasbourg
      get cancelled_path(source: true)
      expect(listed_trains).to eq %w[835001]
    end

    it 'exporte les suppressions en XLS' do
      get cancelled_path(format: :xls, date: '2026-10-15')
      expect(response.media_type).to eq 'application/xls'
      expect(response.headers['Content-Disposition']).to include('suppressions.xls')
      rows = exported_rows
      expect(rows.size).to eq 2
      expect(rows[1]).to include('2026-10-15', 'Strasbourg', '835001', 'Supprimé', 'Régulation du trafic')

      Disturbance.where(train: '835001').update_all(information_payload: [{ 'events' => [{ 'name' => 'Deletion' }] }])
      get cancelled_path(format: :xls, date: '2026-10-15', with_payload: true)
      expect(exported_rows[1]).to include('[{"events"=>[{"name"=>"Deletion"}]}]')
    end
  end

  describe 'statistiques' do
    def chart
      labels = JSON.parse(response.body[/labels: (\[.*?\]),/m, 1])
      values = JSON.parse(response.body[/data: (\[.*?\]),/m, 1])
      labels.zip(values).to_h
    end

    before do
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', information: 'Régulation du trafic')
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835002', date: '2026-10-15', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: saverne, train: '835003', date: '2026-10-16', perturbation: 'Supprimé', provenance: 'Nancy', destination: nil)
    end

    it 'compte les trains distincts perturbés par jour' do
      get stats_path
      expect(response).to have_http_status(:ok)
      expect(chart).to eq('2026-10-15' => 2, '2026-10-16' => 1)
      expect(response.body).to include('Total : 3 train.s')
    end

    it 'filtre sur la gare, le train, la perturbation, l’information et les gares de l’utilisateur' do
      get stats_path(gare: 'Strasbourg')
      expect(chart).to eq('2026-10-15' => 2)

      get stats_path(train: '835002-835003')
      expect(chart).to eq('2026-10-15' => 1, '2026-10-16' => 1)

      get stats_path(perturbation: 'Supprimé')
      expect(chart).to eq('2026-10-15' => 1, '2026-10-16' => 1)

      get stats_path(information: 'Régulation du trafic')
      expect(chart).to eq('2026-10-15' => 1)

      member.sources << saverne
      get stats_path(source: true)
      expect(chart).to eq('2026-10-16' => 1)
    end

    it 'se limite aux perturbations collectées sur la période demandée' do
      Disturbance.where(train: '835003').update_all(created_at: 45.days.ago)

      get stats_path(periode: 30)
      expect(chart).to eq('2026-10-15' => 2)
      expect(response.body).to include('depuis 30 jours')

      get stats_path(periode: 60)
      expect(chart).to eq('2026-10-15' => 2, '2026-10-16' => 1)
    end
  end

  describe 'gares en direct' do
    around { |example| travel_to(Time.zone.local(2026, 11, 30, 12, 0)) { example.run } }

    it "affiche la dernière perturbation du jour de chaque source, et la gare seule quand il n'y en a pas" do
      create_disturbance(source: strasbourg, train: '835001', perturbation: 'Supprimé', information: 'Régulation du trafic')
      saverne
      create_source(gare: 'Colmar', sens: 'Départ')

      get status_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('STRASBOURG -&gt;', 'Train #835001', 'Régulation du trafic', 'Supprimé', 'SAVERNE', 'COLMAR')
      expect(response.body).not_to include('SAVERNE &lt;-')
    end
  end

  describe 'audits' do
    let(:admin) { create_user(admin: true) }

    before do
      sign_in admin
      Audited.audit_class.as_user(admin) do
        @metz = create_source(gare: 'Metz')
        @metz.update!(gare: 'Metz-Ville')
      end
      Audited.audit_class.as_user(member) { create_source(gare: 'Nancy') }
      Audited::Audit.where(auditable_type: 'Source', action: 'update').update_all(created_at: Time.zone.local(2026, 10, 15, 12))
    end

    def listed_changes
      response.body.gsub('&#39;', "'").scan(/'Gare' (?:initialisé à|modifié de) '[^']+'(?: à '[^']+')?/)
    end

    it 'liste les changements, du plus récent au plus ancien' do
      get audits_path(type: 'Source')
      expect(response).to have_http_status(:ok)
      expect(listed_changes).to match_array ["'Gare' initialisé à 'Nancy'", "'Gare' modifié de 'Metz' à 'Metz-Ville'", "'Gare' initialisé à 'Metz'"]
      expect(response.body).to include(admin.email, member.email)
    end

    it "filtre sur la date, l'action, le type et l'utilisateur" do
      get audits_path(date: '2026-10-15')
      expect(listed_changes).to eq ["'Gare' modifié de 'Metz' à 'Metz-Ville'"]

      get audits_path(audit_action: 'create', type: 'Source')
      expect(listed_changes).to match_array ["'Gare' initialisé à 'Nancy'", "'Gare' initialisé à 'Metz'"]

      get audits_path(type: 'Source', user_id: member.id)
      expect(listed_changes).to eq ["'Gare' initialisé à 'Nancy'"]

      get audits_path(type: 'User')
      expect(listed_changes).to be_empty
    end
  end
end
