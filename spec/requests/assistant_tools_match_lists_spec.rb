require 'rails_helper'
require_relative '../support/sample_records'

# Chaque outil de l'assistant doit retenir, pour un même filtre, ce que la page correspondante affiche :
# la page est interrogée, puis l'outil, et les deux sélections sont comparées.
RSpec.describe "Les outils de l'assistant lisent ce que les listes montrent", type: :request do
  include Devise::Test::IntegrationHelpers
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords

  let(:member) { create_user }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ') }
  let(:saverne) { create_source(gare: 'Saverne', sens: 'Arrivée') }

  before { sign_in member }

  # Numéros affichés dans les lignes du tableau (et non dans le champ de recherche).
  def listed_numbers
    response.body.scan(%r{<td>\s*<p>\s*(\d{5,6})\s*</p>\s*</td>}).flatten
  end

  describe 'perturbations' do
    before do
      create_disturbance(source: strasbourg, train: '835001', destination: 'Mulhouse', perturbation: 'Supprimé',
                         information: 'Régulation du trafic', created_at: Time.zone.local(2026, 10, 14, 12))
      create_disturbance(source: strasbourg, train: '835002', destination: 'Colmar', perturbation: 'Retard estimé de 10 min',
                         created_at: Time.zone.local(2026, 10, 15, 12))
      create_disturbance(source: strasbourg, train: '835005', destination: 'Colmar', perturbation: 'Retard estimé de 30 min',
                         information: 'Régulation du trafic ferroviaire', created_at: Time.zone.local(2026, 10, 16, 12))
      create_disturbance(source: strasbourg, train: '835010', destination: 'Mulhouse', perturbation: 'Retard estimé de 100 min',
                         created_at: Time.zone.local(2026, 10, 17, 12))
      create_disturbance(source: strasbourg, train: '835011', destination: 'Mulhouse', perturbation: 'ModifiéRetard estimé de 5 min',
                         created_at: Time.zone.local(2026, 10, 17, 13))
      create_disturbance(source: strasbourg, train: '835012', destination: 'Mulhouse', perturbation: 'SuppriméAutocars de remplacement',
                         created_at: Time.zone.local(2026, 10, 17, 14))
      create_disturbance(source: strasbourg, train: '835013', destination: 'Mulhouse', perturbation: 'Arrêt supplémentaire',
                         created_at: Time.zone.local(2026, 10, 17, 15))
      create_disturbance(source: strasbourg, train: '835014', destination: 'Mulhouse', created_at: Time.zone.local(2026, 10, 18, 12)).discard
      create_disturbance(source: saverne, train: '86381', provenance: 'Colmar', destination: nil, perturbation: 'Supprimé',
                         created_at: Time.zone.local(2026, 10, 16, 9))
      create_disturbance(source: saverne, train: '839553', provenance: 'Nancy', destination: nil, perturbation: 'Modifié',
                         created_at: Time.zone.local(2026, 10, 18, 9))
      member.sources << saverne
      Filter.create!(user: member, name: 'Mes trains', trains: '835001;835010-835012')
    end

    let(:own_filter) { Filter.find_by!(name: 'Mes trains') }

    it 'retient, filtre par filtre, les relevés que la page Perturbations liste' do
      {
        {} => {},
        { doublons: true } => { include_duplicates: true },
        { du: '2026-10-15', au: '2026-10-16' } => { from: '2026-10-15', to: '2026-10-16' },
        { du: '2026-10-17', au: '2026-10-17' } => { from: '2026-10-17', to: '2026-10-17' },
        { gare: 'Colmar' } => { station: 'Colmar' },
        { gare: 'Saverne' } => { station: 'Saverne' },
        { train: '835005' } => { trains: '835005' },
        { train: '835001-835005' } => { trains: '835001-835005' },
        { train: '86381; 835005-835010 ;839553' } => { trains: '86381; 835005-835010 ;839553' },
        { perturbation: 'Supprimé' } => { kind: 'Supprimé' },
        { perturbation: 'Retard' } => { kind: 'Retard' },
        { perturbation: 'Modifié' } => { kind: 'Modifié' },
        { perturbation: 'Arrêt' } => { kind: 'Arrêt supplémentaire' },
        { perturbation: 'Autocars de remplacement' } => { kind: 'Autocars de remplacement' },
        { perturbation: 'Retard > 15 min' } => { min_delay: 15 },
        { perturbation: 'Retard > 30 min' } => { min_delay: 30 },
        { perturbation: 'Retard > 60 min' } => { min_delay: 60 },
        { perturbation: 'Retard estimé de 10 min' } => { exact_delay: 10 },
        { perturbation: 'Retard estimé de 5 min' } => { exact_delay: 5 },
        { information: 'Régulation du trafic' } => { information: 'Régulation du trafic' },
        { filter_id: own_filter.id } => { saved_filter: 'Mes trains' },
        { source: true } => { my_stations_only: true },
        { du: '2026-10-14', au: '2026-10-17', gare: 'Strasbourg', perturbation: 'Retard > 15 min', train: '835000-835099' } =>
          { from: '2026-10-14', to: '2026-10-17', station: 'Strasbourg', min_delay: 15, trains: '835000-835099' }
      }.each do |page_filters, arguments|
        get disturbances_path(page_filters)
        result = Assistant::DisturbancesTool.new(member).call(**arguments)

        expect(result[:disturbances].pluck(:train)).to eq(listed_numbers), "#{page_filters} : la page liste #{listed_numbers}"
        expect(result[:total]).to eq(listed_numbers.size), "#{page_filters} : la page compte #{listed_numbers.size}"
      end
    end

    it 'compte par jour les trains distincts que la page Statistiques trace' do
      {
        {} => {},
        { gare: 'Colmar' } => { station: 'Colmar' },
        { train: '835001-835011' } => { trains: '835001-835011' },
        { perturbation: 'Supprimé' } => { kind: 'Supprimé' },
        { information: 'Régulation du trafic' } => { information: 'Régulation du trafic' },
        { source: true } => { my_stations_only: true }
      }.each do |page_filters, arguments|
        Disturbance.where(train: %w[835001 835002]).update_all(date: '2026-10-14')
        Disturbance.where(train: '835005').update_all(train: '835002', date: '2026-10-14')

        get stats_path(page_filters)
        labels = JSON.parse(response.body[/labels: (\[.*?\]),/m, 1])
        values = JSON.parse(response.body[/data: (\[.*?\]),/m, 1])
        result = Assistant::DisturbancesTool.new(member).call(group_by: 'day', include_duplicates: true, **arguments)

        expect(result[:groups].to_h { |group| [group[:day], group[:trains]] }).to eq(labels.zip(values).to_h), page_filters.to_s
        expect(result[:trains]).to eq(values.sum), page_filters.to_s
      end
    end
  end

  describe 'suppressions' do
    before do
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', information: 'Régulation du trafic')
      create_disturbance(source: saverne, train: '835002', date: '2026-10-16', perturbation: 'Supprimé', provenance: 'Nancy', destination: nil)
      create_disturbance(source: strasbourg, train: '835003', date: '2026-10-16', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835004', date: '2026-10-17', perturbation: 'Supprimé').discard
      create_disturbance(source: strasbourg, train: '835005', date: '2026-10-17', perturbation: 'SuppriméAutocars de remplacement')
      create_disturbance(source: strasbourg, train: '835006', date: '2026-10-18', perturbation: 'Supprimé', destination: 'Colmar')
      member.sources << strasbourg
      Filter.create!(user: member, name: 'Mes trains', trains: '835002;835006')
    end

    it 'retient, filtre par filtre, les trains supprimés que la page Suppressions liste' do
      {
        {} => {},
        { date: '2026-10-16' } => { from: '2026-10-16', to: '2026-10-16' },
        { date: '2026-10-15', date_fin: '2026-10-16' } => { from: '2026-10-15', to: '2026-10-16' },
        { gare: 'Nancy' } => { station: 'Nancy' },
        { gare: 'Strasbourg' } => { station: 'Strasbourg' },
        { train: '835001-835001;835009' } => { trains: '835001-835001;835009' },
        { train: '835002-835006' } => { trains: '835002-835006' },
        { information: 'Régulation du trafic' } => { information: 'Régulation du trafic' },
        { filter_id: Filter.find_by!(name: 'Mes trains').id } => { saved_filter: 'Mes trains' },
        { source: true } => { my_stations_only: true },
        { date: '2026-10-15', date_fin: '2026-10-18', gare: 'Strasbourg', source: true } =>
          { from: '2026-10-15', to: '2026-10-18', station: 'Strasbourg', my_stations_only: true }
      }.each do |page_filters, arguments|
        get cancelled_path(page_filters)
        result = Assistant::CancelledTrainsTool.new(member).call(**arguments)

        expect(result[:cancelled_trains].pluck(:train)).to eq(listed_numbers), "#{page_filters} : la page liste #{listed_numbers}"
        expect(result[:total]).to eq(listed_numbers.size), "#{page_filters} : la page compte #{listed_numbers.size}"
      end
    end
  end

  describe 'services' do
    before do
      create_service(numéro_service: '835001', date: Date.new(2026, 10, 15), mode: 'Train', origine: 'Strasbourg', destination: 'Mulhouse',
                     created_at: 4.hours.ago)
      create_service(numéro_service: '835002', date: Date.new(2026, 10, 16), mode: 'Train', origine: 'Saverne', destination: 'Strasbourg',
                     created_at: 3.hours.ago)
      create_service(numéro_service: '44125', date: Date.new(2026, 10, 16), mode: 'Car', origine: 'Colmar', destination: 'Munster',
                     created_at: 2.hours.ago)
      create_service(numéro_service: '835010', date: Date.new(2026, 10, 17), mode: 'TramTrain', origine: 'Mulhouse', destination: 'Thann',
                     created_at: 1.hour.ago)
    end

    it 'retient, filtre par filtre, les services que la page Services liste' do
      {
        {} => {},
        { du: '2026-10-16', au: '2026-10-16' } => { from: '2026-10-16', to: '2026-10-16' },
        { mode: 'Car' } => { mode: 'Car' },
        { mode: 'TramTrain' } => { mode: 'TramTrain' },
        { num_service: '835001-835005;44125' } => { service_numbers: '835001-835005;44125' },
        { num_service: '835010' } => { service_numbers: '835010' },
        { gare: 'Strasbourg' } => { station: 'Strasbourg' },
        { du: '2026-10-15', au: '2026-10-17', mode: 'Train', gare: 'Strasbourg', num_service: '835002' } =>
          { from: '2026-10-15', to: '2026-10-17', mode: 'Train', station: 'Strasbourg', service_numbers: '835002' }
      }.each do |page_filters, arguments|
        get services_path(page_filters)
        result = Assistant::ServicesTool.new(member).call(**arguments)

        expect(result[:services].pluck(:number)).to eq(listed_numbers), "#{page_filters} : la page liste #{listed_numbers}"
        expect(result[:total]).to eq(listed_numbers.size), "#{page_filters} : la page compte #{listed_numbers.size}"
      end
    end
  end

  describe 'gares en direct' do
    around { |example| travel_to(Time.zone.local(2026, 11, 30, 12, 0)) { example.run } }

    it 'donne la dernière perturbation du jour que la page Gares en direct affiche pour chaque source' do
      create_disturbance(source: strasbourg, train: '835001', perturbation: 'Supprimé', created_at: 2.hours.ago)
      create_disturbance(source: strasbourg, train: '835002', perturbation: 'Retard estimé de 10 min', created_at: 1.hour.ago)
      create_disturbance(source: saverne, train: '835003', provenance: 'Nancy', destination: nil, created_at: 2.days.ago)
      create_source(gare: 'Colmar', sens: 'Départ')

      get status_path
      result = Assistant::LiveStationsTool.new(member).call

      expect(result[:disturbed].pluck(:train)).to eq response.body.scan(/Train #(\d+)/).flatten
      expect(result[:disturbed]).to eq [{ station: 'Strasbourg', direction: 'Départ', train: '835002', destination: 'Mulhouse',
                                          disturbance: 'Retard estimé de 10 min', collected_at: '2026-11-30 11:00' }]
      expect(result[:quiet_stations]).to eq %w[Colmar Saverne]
      expect(response.body).to include('COLMAR', 'SAVERNE')
    end
  end
end
