require 'rails_helper'
require_relative '../../support/sample_records'

# Ce que l'outil des perturbations ajoute aux filtres de la page : la lecture des noms écrits par le modèle, les décomptes
# par groupe, les limites de taille et les refus. L'accord avec la page elle-même est vérifié dans
# spec/requests/assistant_tools_match_lists_spec.rb.
RSpec.describe Assistant::DisturbancesTool do
  include SampleRecords

  let(:member) { create_user }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ') }
  let(:chalons) { create_source(gare: ' Châlons en Champagne', sens: 'Arrivée') }
  let(:tool) { described_class.new(member) }

  def trains_of(result)
    result[:disturbances].pluck(:train)
  end

  describe 'la gare' do
    before do
      create_disturbance(source: strasbourg, train: '835001', destination: 'Châlons-en-Champagne')
      create_disturbance(source: chalons, train: '835002', provenance: 'Strasbourg', destination: nil)
      create_disturbance(source: strasbourg, train: '835003', destination: 'Mulhouse-Ville')
      create_disturbance(source: strasbourg, train: '835004', destination: 'Mulhouse')
      create_disturbance(source: create_source(gare: 'Saint Amarin'), train: '835005', destination: 'Saint-Dié-des-Vosges')
    end

    it 'réunit les écritures qui ne diffèrent que par la casse, les accents ou la ponctuation, et les redit' do
      result = tool.call(station: 'chalons en champagne')

      expect(trains_of(result)).to match_array %w[835001 835002]
      expect(result[:filters][:stations]).to match_array ['Châlons en Champagne', 'Châlons-en-Champagne']
    end

    it "accepte un nom partiel s'il ne désigne qu'une gare" do
      expect(trains_of(tool.call(station: 'Châlons'))).to match_array %w[835001 835002]
    end

    it 'garde le nom exact quand il existe, et signale les gares au nom proche qui ne sont pas comptées' do
      result = tool.call(station: 'Mulhouse')

      expect(trains_of(result)).to eq %w[835004]
      expect(result[:filters]).to eq(stations: ['Mulhouse'], similar_stations: ['Mulhouse-Ville'])
    end

    it 'demande de préciser quand plusieurs gares correspondent' do
      expect(tool.call(station: 'Saint')).to eq(
        error: "Plusieurs gares connues correspondent à « Saint » : Saint Amarin et Saint-Dié-des-Vosges. Demandez à l'utilisateur de préciser."
      )
    end

    it 'dit que la gare est introuvable, avec les écritures approchantes' do
      expect(tool.call(station: 'Marseille')).to eq(error: '« Marseille » est introuvable parmi les gares connues.')
      expect(tool.call(station: 'St Amarin')[:error]).to eq '« St Amarin » est introuvable parmi les gares connues. Écritures approchantes : Saint Amarin.'
    end
  end

  describe "l'information" do
    before do
      create_disturbance(source: strasbourg, train: '835001', information: 'Régulation du trafic')
      create_disturbance(source: strasbourg, train: '835002', information: "Panne d'un train")
      create_disturbance(source: strasbourg, train: '835003', information: 'Panne de signalisation')
      create_disturbance(source: strasbourg, train: '835004', information: nil)
    end

    it "retrouve le libellé exact à partir d'un mot, sans tenir compte de la casse ni des accents" do
      result = tool.call(information: 'regulation')

      expect(trains_of(result)).to eq %w[835001]
      expect(result[:filters]).to eq(information: ['Régulation du trafic'])
    end

    it 'demande de préciser quand le mot désigne plusieurs causes' do
      expect(tool.call(information: 'panne')[:error]).to eq "Plusieurs informations connues correspondent à « panne » : Panne d'un train et " \
                                                            "Panne de signalisation. Demandez à l'utilisateur de préciser."
    end
  end

  describe 'les filtres enregistrés et les gares suivies' do
    before do
      %w[835001 835002 835003].each { |train| create_disturbance(source: strasbourg, train: train) }
      create_disturbance(source: chalons, train: '835004', provenance: 'Reims', destination: nil)
    end

    it "applique le filtre de l'utilisateur retrouvé par son nom, et le redit" do
      Filter.create!(user: member, name: 'Ligne de Saverne', trains: '835001;835003')

      result = tool.call(saved_filter: 'ligne de saverne')

      expect(trains_of(result)).to match_array %w[835001 835003]
      expect(result[:filters]).to eq(saved_filter: { name: 'Ligne de Saverne', trains: '835001;835003' })
    end

    it "n'applique jamais le filtre d'un autre utilisateur (critique)" do
      Filter.create!(user: create_user, name: 'Pas le mien', trains: '835002')

      expect(tool.call(saved_filter: 'Pas le mien')).to eq(error: "L'utilisateur n'a enregistré aucun filtre.")

      Filter.create!(user: member, name: 'Le mien', trains: '835001')
      expect(described_class.new(member.reload).call(saved_filter: 'Pas le mien')[:error])
        .to start_with("« Pas le mien » est introuvable parmi les filtres enregistrés par l'utilisateur.")
    end

    it 'refuse un filtre dont les numéros sont illisibles, au lieu de planter' do
      Filter.create!(user: member, name: 'Vide', trains: ';')

      expect(tool.call(saved_filter: 'Vide')[:error]).to eq 'Le filtre « Vide » ne contient pas de numéros de train lisibles (« ; »).'
    end

    it "se limite aux gares que l'utilisateur suit, et les nomme" do
      member.sources << chalons

      result = tool.call(my_stations_only: true)

      expect(trains_of(result)).to eq %w[835004]
      expect(result[:filters]).to eq(my_stations: ['Châlons en Champagne (Arrivée)'])
    end

    it "ne compte pas les doublons écartés dans les gares suivies, sauf si on les demande" do
      member.sources << strasbourg
      Disturbance.find_by!(train: '835002').discard

      expect(trains_of(tool.call(my_stations_only: true))).to match_array %w[835001 835003]
      expect(tool.call(my_stations_only: true, include_duplicates: true)[:disturbances]).to include(a_hash_including(train: '835002', duplicate: true))
    end

    it "dit que l'utilisateur ne suit aucune gare plutôt que de répondre zéro" do
      expect(tool.call(my_stations_only: true)).to eq(error: "L'utilisateur ne suit aucune gare : « mes gares » ne désigne rien pour lui.")
    end
  end

  describe 'la période' do
    before do
      create_disturbance(source: strasbourg, train: '835001', created_at: Time.zone.local(2026, 10, 14, 12))
      create_disturbance(source: strasbourg, train: '835002', created_at: Time.zone.local(2026, 10, 15, 12))
      create_disturbance(source: strasbourg, train: '835003', created_at: Time.zone.local(2026, 10, 16, 12))
    end

    it "accepte une seule borne, là où la page demande les deux" do
      expect(trains_of(tool.call(from: '2026-10-15'))).to match_array %w[835002 835003]
      expect(trains_of(tool.call(to: '2026-10-15'))).to match_array %w[835001 835002]
    end

    it 'refuse une date illisible ou une période à l’envers' do
      expect(tool.call(from: '15/10/2026')).to eq(error: 'La date « 15/10/2026 » est illisible : le format attendu est AAAA-MM-JJ.')
      expect(tool.call(from: '2026-10-16', to: '2026-10-14')).to eq(error: "La période est à l'envers : elle commence le 2026-10-16 et finit le 2026-10-14.")
    end
  end

  describe 'les décomptes' do
    before do
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Supprimé', information: 'Régulation du trafic')
      create_disturbance(source: strasbourg, train: '835001', date: '2026-10-15', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: strasbourg, train: '835002', date: '2026-10-15', perturbation: 'Retard estimé de 10 min')
      create_disturbance(source: chalons, train: '835003', date: '2026-11-02', perturbation: 'Supprimé', provenance: 'Reims', destination: nil)
    end

    it 'compte les relevés et les trains différents, un train comptant une fois par jour de circulation' do
      expect(tool.call).to include(total: 4, trains: 3, complete_list: true)
    end

    it 'regroupe par jour et par mois dans l’ordre du calendrier' do
      expect(tool.call(group_by: 'day')).to include(
        grouped_by: 'day', groups_total: 2, complete_list: true,
        groups: [{ day: '2026-10-15', total: 3, trains: 2 }, { day: '2026-11-02', total: 1, trains: 1 }]
      )
      expect(tool.call(group_by: 'month')[:groups]).to eq [{ month: '2026-10', total: 3, trains: 2 }, { month: '2026-11', total: 1, trains: 1 }]
    end

    it 'regroupe par gare, perturbation, information ou train, du groupe le plus fourni au moins fourni' do
      expect(tool.call(group_by: 'station')[:groups]).to eq [{ station: 'Strasbourg', total: 3, trains: 2 },
                                                              { station: 'Châlons en Champagne', total: 1, trains: 1 }]
      expect(tool.call(group_by: 'disturbance')[:groups]).to eq [{ disturbance: 'Retard estimé de 10 min', total: 2, trains: 2 },
                                                                  { disturbance: 'Supprimé', total: 2, trains: 2 }]
      expect(tool.call(group_by: 'information')[:groups]).to eq [{ information: 'Non renseigné', total: 3, trains: 3 },
                                                                  { information: 'Régulation du trafic', total: 1, trains: 1 }]
      expect(tool.call(group_by: 'train')[:groups].first).to eq(train: '835001', total: 2, trains: 1)
    end

    it 'cumule les filtres avec le regroupement' do
      expect(tool.call(kind: 'Supprimé', group_by: 'station')).to include(total: 2, trains: 2, groups_total: 2)
    end

    it 'refuse un regroupement, une nature ou un retard inconnus' do
      expect(tool.call(group_by: 'weekday')[:error]).to eq '« weekday » n\'est pas un regroupement connu : day, month, station, disturbance, information ou train.'
      expect(tool.call(kind: 'Annulé')[:error]).to start_with('« Annulé » n\'est pas une nature de perturbation connue : Supprimé, Retard')
      expect(tool.call(min_delay: 'beaucoup')[:error]).to eq '« beaucoup » n\'est pas un nombre entier : le retard minimal se donne en minutes.'
    end

    it 'refuse des numéros de train illisibles, en donnant le format attendu' do
      expect(tool.call(trains: '835001, 835002')[:error]).to start_with('Les numéros « 835001, 835002 » sont illisibles : le format attendu est un numéro (835017)')
    end
  end

  describe 'le volume' do
    it 'ne rend jamais plus de vingt relevés, les plus récents, et le dit (critique)' do
      25.times { |rank| create_disturbance(source: strasbourg, train: (835_100 + rank).to_s, created_at: rank.minutes.ago) }

      result = tool.call

      expect(result).to include(total: 25, trains: 25, complete_list: false)
      expect(trains_of(result)).to eq((835_100..835_119).map(&:to_s))
    end

    it 'ne rend jamais plus de soixante groupes, les plus récents pour un calendrier, et le dit (critique)' do
      70.times { |rank| create_disturbance(source: strasbourg, train: '835001', date: (Date.new(2026, 1, 1) + rank).to_s) }

      result = tool.call(group_by: 'day')

      expect(result).to include(total: 70, groups_total: 70, complete_list: false)
      expect(result[:groups].size).to eq 60
      expect(result[:groups].first[:day]).to eq '2026-01-11'
      expect(result[:groups].last[:day]).to eq '2026-03-11'
    end

    it 'classe les jours du plus fourni au moins fourni quand on le demande, sur toute la période et non sur les plus récents (critique)' do
      70.times { |rank| create_disturbance(source: strasbourg, train: '835001', date: (Date.new(2026, 1, 1) + rank).to_s) }
      3.times { |rank| create_disturbance(source: strasbourg, train: (835_010 + rank).to_s, date: '2026-01-03') }
      create_disturbance(source: strasbourg, train: '835002', date: '2026-01-05', perturbation: 'Supprimé')
      create_disturbance(source: strasbourg, train: '835002', date: '2026-01-05', perturbation: 'Modifié')

      chronological = tool.call(group_by: 'day')
      expect(chronological[:groups].pluck(:day)).not_to include('2026-01-03')
      expect(chronological[:warning]).to eq 'Seuls les 60 groupes les plus récents sont donnés, sur 70. Pour trouver les plus fournis, ' \
                                             'redemande avec rank_by ; pour tout lire, réduis la période ou regroupe par mois.'

      ranked = tool.call(group_by: 'day', rank_by: 'total')
      expect(ranked[:groups].first(2)).to eq [{ day: '2026-01-03', total: 4, trains: 4 }, { day: '2026-01-05', total: 3, trains: 2 }]
      expect(ranked[:warning]).to eq 'Seuls les 60 groupes les plus fournis sont donnés, sur 70.'
      expect(tool.call(group_by: 'day', rank_by: 'trains', from: '2020-01-01')[:groups].first).to eq(day: '2026-01-03', total: 4, trains: 4)
      expect(tool.call(group_by: 'day', rank_by: 'heures')[:error]).to eq "« heures » n'est pas un classement connu : total ou trains."
      expect(tool.call(group_by: 'month')).not_to have_key(:warning)
    end

    it "n'envoie pas la charge utile des relevés" do
      create_disturbance(source: strasbourg, train: '835001', information_payload: [{ 'events' => [{ 'description' => 'charge-utile' }] }])

      expect(tool.call.to_json).not_to include('charge-utile', 'events')
    end
  end

  it "répond une seule fois à la même demande dans une conversation" do
    create_disturbance(source: strasbourg, train: '835001')

    expect(tool.call(station: 'Strasbourg')).to include(total: 1)
    expect(tool.call(station: 'Strasbourg')).to eq(already_asked: Assistant::Tool::ALREADY_ASKED)
  end

  it "refuse un paramètre que l'outil ne connaît pas" do
    expect(tool.call(sql: 'DROP TABLE users')[:error]).to include('unknown keyword: sql')
  end
end
