require 'rails_helper'
require_relative '../../support/sample_records'

# Les outils des suppressions, des services, des gares en direct et des filtres : ce qu'ils ajoutent aux pages qu'ils
# reprennent. L'accord avec les pages elles-mêmes est vérifié dans spec/requests/assistant_tools_match_lists_spec.rb.
RSpec.describe 'Outils des listes ouvertes à tous' do
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords

  let(:member) { create_user }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ') }
  let(:saverne) { create_source(gare: 'Saverne', sens: 'Arrivée') }

  describe Assistant::CancelledTrainsTool do
    let(:tool) { described_class.new(member) }

    before do
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', information: 'Régulation du trafic')
      create_disturbance(source: saverne, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', provenance: 'Nancy', destination: nil)
      create_disturbance(source: saverne, train: '835002', date: '2026-11-02', perturbation: 'Supprimé', provenance: 'Nancy', destination: nil)
      create_disturbance(source: strasbourg, train: '835003', date: '2026-11-02', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835004', date: '2026-11-02', perturbation: 'SuppriméAutocars de remplacement')
      create_disturbance(source: strasbourg, train: '835005', date: '2026-11-03', perturbation: 'Supprimé').discard
    end

    it 'ne compte que les trains supprimés gardés : ni retard, ni autocar de remplacement, ni doublon écarté' do
      expect(tool.call).to include(total: 3, trains: 2, complete_list: true)
      expect(tool.call(from: '2026-11-01')[:cancelled_trains].pluck(:train)).to eq %w[835002]
    end

    it 'liste les suppressions du jour de circulation le plus récent au plus ancien' do
      expect(tool.call[:cancelled_trains].pluck(:date)).to eq %w[2026-11-02 2026-10-15 2026-10-15]
    end

    it 'regroupe par jour, mois, gare, information ou train' do
      expect(tool.call(group_by: 'month')[:groups]).to eq [{ month: '2026-10', total: 2, trains: 1 }, { month: '2026-11', total: 1, trains: 1 }]
      expect(tool.call(group_by: 'station')[:groups]).to eq [{ station: 'Saverne', total: 2, trains: 2 }, { station: 'Strasbourg', total: 1, trains: 1 }]
      expect(tool.call(group_by: 'information')[:groups]).to eq [{ information: 'Non renseigné', total: 2, trains: 2 },
                                                                  { information: 'Régulation du trafic', total: 1, trains: 1 }]
      expect(tool.call(group_by: 'disturbance')[:error]).to start_with('« disturbance » n\'est pas un regroupement connu : day, month, station, information ou train.')
      expect(tool.call(group_by: 'month', rank_by: 'total')[:groups].first).to eq(month: '2026-10', total: 2, trains: 1)
    end

    it 'accepte une seule borne de période, sur le jour de circulation' do
      expect(tool.call(to: '2026-10-31')).to include(total: 2, trains: 1)
    end

    it "n'applique jamais le filtre d'un autre utilisateur (critique)" do
      Filter.create!(user: create_user, name: 'Pas le mien', trains: '835002')

      expect(tool.call(saved_filter: 'Pas le mien')).to eq(error: "L'utilisateur n'a enregistré aucun filtre.")
    end
  end

  describe Assistant::ServicesTool do
    let(:tool) { described_class.new(member) }

    before do
      create_service(numéro_service: '835001', date: Date.new(2026, 10, 15), mode: 'Train', origine: 'Strasbourg', destination: 'Mulhouse')
      create_service(numéro_service: '835002', date: Date.new(2026, 10, 16), mode: 'Train', origine: 'Saverne', destination: 'Strasbourg')
      create_service(numéro_service: '44125', date: Date.new(2026, 10, 16), mode: 'Car', origine: 'Colmar', destination: 'Munster')
      create_service(numéro_service: '835010', date: Date.new(2026, 11, 2), mode: 'TramTrain', origine: 'Mulhouse', destination: 'Thann')
    end

    it 'compte les services et donne les plus récents, sans jamais dépasser vingt lignes' do
      20.times { |rank| create_service(numéro_service: (836_000 + rank).to_s, date: Date.new(2026, 11, 3)) }

      result = tool.call

      expect(result).to include(total: 24, complete_list: false)
      expect(result[:services].size).to eq 20
      expect(result[:services].first.keys).to eq %i[date mode number departure_time station destination]
    end

    it 'regroupe par jour, mois, mode, gare de départ ou destination' do
      expect(tool.call(group_by: 'day')[:groups]).to eq [{ day: '2026-10-15', total: 1 }, { day: '2026-10-16', total: 2 }, { day: '2026-11-02', total: 1 }]
      expect(tool.call(group_by: 'month')[:groups]).to eq [{ month: '2026-10', total: 3 }, { month: '2026-11', total: 1 }]
      expect(tool.call(group_by: 'day', rank_by: 'total')[:groups].first).to eq(day: '2026-10-16', total: 2)
      expect(tool.call(group_by: 'mode')[:groups]).to eq [{ mode: 'Train', total: 2 }, { mode: 'Car', total: 1 }, { mode: 'TramTrain', total: 1 }]
      expect(tool.call(group_by: 'station')[:groups].pluck(:station)).to eq %w[Colmar Mulhouse Saverne Strasbourg]
      expect(tool.call(group_by: 'destination', station: 'Strasbourg')[:groups]).to eq [{ destination: 'Mulhouse', total: 1 }, { destination: 'Strasbourg', total: 1 }]
    end

    it 'retrouve le mode et la gare écrits autrement, et les redit' do
      expect(tool.call(mode: 'car', station: 'colmar')).to include(total: 1, filters: { modes: ['Car'], stations: ['Colmar'] })
    end

    it 'refuse un mode, une gare ou des numéros qu’il ne peut pas lire' do
      expect(tool.call(mode: 'Avion')[:error]).to eq '« Avion » est introuvable parmi les modes de transport connus.'
      expect(tool.call(station: 'Marseille')[:error]).to eq '« Marseille » est introuvable parmi les gares connues.'
      expect(tool.call(service_numbers: 'tous')).to include(total: 0)
      expect(tool.call(service_numbers: '835001 à 835005')[:error]).to start_with('Les numéros « 835001 à 835005 » sont illisibles')
    end
  end

  describe Assistant::LiveStationsTool do
    around { |example| travel_to(Time.zone.local(2026, 11, 30, 12, 0)) { example.run } }

    let(:tool) { described_class.new(member) }

    before do
      create_disturbance(source: strasbourg, train: '835001', perturbation: 'Supprimé', information: 'Régulation du trafic', created_at: 1.hour.ago)
      create_disturbance(source: saverne, train: '835002', provenance: 'Nancy', destination: nil, created_at: 2.days.ago)
      create_source(gare: 'Strasbourg', sens: 'Arrivée')
    end

    it 'donne la dernière perturbation du jour de chaque source, et les gares sans perturbation' do
      expect(tool.call).to eq(
        date: '2026-11-30', watched: 3, quiet_stations: ['Saverne'],
        disturbed: [{ station: 'Strasbourg', direction: 'Départ', train: '835001', destination: 'Mulhouse', disturbance: 'Supprimé',
                      information: 'Régulation du trafic', collected_at: '2026-11-30 11:00' }]
      )
    end

    it 'se limite à une gare, ou aux gares que l’utilisateur suit' do
      member.sources << saverne

      expect(tool.call(station: 'strasbourg')).to include(watched: 2, quiet_stations: [])
      expect(tool.call(my_stations_only: true)).to include(watched: 1, disturbed: [], quiet_stations: ['Saverne'])
      expect(tool.call(station: 'Colmar')[:error]).to eq '« Colmar » est introuvable parmi les gares surveillées.'
    end

    it "dit que l'utilisateur ne suit aucune gare plutôt que de répondre par une liste vide" do
      expect(tool.call(my_stations_only: true)).to eq(error: "L'utilisateur ne suit aucune gare : « mes gares » ne désigne rien pour lui.")
    end
  end

  describe Assistant::SavedFiltersTool do
    it "ne donne que les filtres de l'utilisateur lui-même (critique)" do
      Filter.create!(user: member, name: 'Ligne de Saverne', trains: '835001;835003')
      Filter.create!(user: create_user, name: 'Pas le mien', trains: '835002')

      expect(described_class.new(member).call).to eq(total: 1, complete_list: true,
                                                     saved_filters: [{ name: 'Ligne de Saverne', trains: '835001;835003' }])
    end
  end
end
