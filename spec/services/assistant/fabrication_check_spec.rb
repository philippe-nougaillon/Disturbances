require 'rails_helper'

RSpec.describe Assistant::FabricationCheck do
  # Ce que le modèle a lu pendant le tour : le résultat d'un outil, la demande qu'il lui a faite, la question de l'utilisateur.
  let(:read_this_turn) do
    ['{"total":12,"trains":9,"filters":{"stations":["Strasbourg"]},"complete_list":false,"disturbances":[{"id":2056398,' \
     '"collected_at":"2026-11-12 13:48","date":"2026-11-12","station":"Strasbourg","direction":"Départ","train":"835017",' \
     '"destination":"Saverne","scheduled_time":"13:52","actual_time":"14:07","disturbance":"Retard estimé de 15 min",' \
     '"information":"Régulation du trafic"}]}',
     '{"station":"Strasbourg","from":"2026-11-12","to":"2026-11-19"}',
     'et le train d’après ?']
  end

  # Ce que la réponse contient et que les sources ne contiennent pas, le jour où la question est posée.
  def fabrications_in(answer, sources = read_this_turn, today: Date.new(2026, 11, 19))
    described_class.call(answer, sources, today)
  end

  # ==================== TESTS CRITIQUES ====================
  # L'assistant ne doit jamais affirmer une donnée qu'aucun outil n'a rendue.

  it 'relève une date absente des sources (critique)' do
    expect(fabrications_in('Le train suivant a été supprimé le 18 novembre 2026.')).to eq ['18 novembre 2026']
  end

  it 'relève un horaire absent des sources (critique)' do
    expect(fabrications_in('Il devait partir le 12 novembre à 9h00 et il est parti à 11:30.')).to eq %w[9h00 11:30]
  end

  it 'relève un nombre absent des sources, numéro de train compris (critique)' do
    expect(fabrications_in('Le train 835099 a eu 25 minutes de retard.')).to eq %w[835099 25]
  end

  it 'relève un nom propre absent des sources (critique)' do
    expect(fabrications_in('Il allait de Strasbourg à Colmar.')).to eq ['Colmar']
  end

  it "ne dispense ni la date, ni l'horaire, ni le nom d'avoir une source sur une ligne de déduction (critique)" do
    expect(fabrications_in('Déduction : le suivant serait le 18 novembre à 9h00, à Colmar.')).to eq ['18 novembre', '9h00', 'Colmar']
  end

  # ==================== /TESTS CRITIQUES ====================

  it 'ne relève rien dans une réponse qui ne cite que ce que les sources contiennent' do
    answer = 'À **Strasbourg**, du **12 au 19 novembre 2026**, il y a **12 relevés** pour 9 trains. Le plus récent est le train **835017** ' \
             'pour Saverne, prévu à **13:52** et parti à 14h07 : « Retard estimé de 15 min », cause « Régulation du trafic ».'

    expect(fabrications_in(answer)).to be_empty
  end

  it 'admet la date du jour sans source' do
    expect(fabrications_in('Nous sommes le samedi 21 novembre 2026.', today: Date.new(2026, 11, 21))).to be_empty
  end

  it 'veut qu’un jour cité seul figure dans une date des sources' do
    expect(fabrications_in('Il y a des relevés le 12, mais pas le 18.')).to eq ['le 18']
  end

  it 'veut qu’une année citée seule figure dans une date des sources' do
    expect(fabrications_in('En 2026 comme en 2025.')).to eq ['2025']
  end

  it 'admet un mois que la source donne sous la forme AAAA-MM, et relève celui qu’elle ne donne pas' do
    sources = ['{"grouped_by":"month","groups":[{"month":"2026-10","total":3,"trains":2}]}']

    expect(fabrications_in('En octobre 2026, il y a 3 relevés pour 2 trains.', sources)).to be_empty
    expect(fabrications_in('En septembre 2026, il y a 3 relevés.', sources)).to eq ['septembre 2026']
  end

  it 'admet un retard lu en minutes et redit en heures et minutes, pas une heure qui ne serait qu’un nombre lu ailleurs' do
    sources = ['{"total":9,"disturbances":[{"disturbance":"Retard estimé de 90 min"}]}', '{"min_delay":120}']

    expect(fabrications_in('Le retard est de 1 h 30, au-delà du seuil de 2 heures demandé.', sources)).to be_empty
    expect(fabrications_in('Le train est parti à 9h00.', sources)).to eq ['9h00']
  end

  it 'admet un mois cité sans jour quand il tombe dans une période demandée à un outil, pas un mois hors de cette période' do
    sources = ['{"from":"2023-01-01","to":"2023-12-31","group_by":"month"}', '{"groups":[{"month":"2023-10","total":3,"trains":2}]}']

    expect(fabrications_in("- Octobre 2023 : 3 relevés\n- Novembre 2023 : aucun relevé\n- 2023-12 : aucun relevé", sources)).to be_empty
    expect(fabrications_in('En janvier 2024, aucun relevé.', sources)).to eq ['janvier 2024']
    expect(fabrications_in('Le 18 novembre 2023, aucun relevé.', sources)).to eq ['18 novembre 2023']
  end

  it 'admet les mots du vocabulaire donné au modèle, mais ni ses nombres ni ses dates' do
    vocabulary = ['Cause annoncée de la perturbation, par exemple « Régulation du trafic » ; depuis 30 jours : du 2026-10-18']

    expect(described_class.call('Avec le filtre Cause annoncée, il y a 12 relevés.', read_this_turn, Date.new(2026, 11, 19), vocabulary)).to be_empty
    expect(described_class.call('Avec le filtre Cause annoncée, 30 relevés depuis le 18 octobre.', read_this_turn, Date.new(2026, 11, 19), vocabulary))
      .to eq ['18 octobre', '30']
  end

  it 'tient pour des déductions les lignes qui suivent « Déduction : » seule sur sa ligne, jusqu’à la ligne vide' do
    answer = "Il y a 12 relevés pour 9 trains.\n\nDéduction :\n- cela fait 3 relevés de plus que de trains\n- soit 75 % de trains\n\nIl y a aussi 40 services."

    expect(fabrications_in(answer)).to eq ['40']
  end

  it 'admet un nombre calculé sur une ligne annoncée comme une déduction' do
    expect(fabrications_in("Il y a 12 relevés pour 9 trains.\nDéduction : cela fait 3 relevés de plus que de trains.")).to be_empty
  end

  it 'ne tient pas pour source ce qu’une ligne de déduction a avancé plus tôt dans la conversation' do
    sources = read_this_turn + ["Il y a 12 relevés pour 9 trains.\nDéduction : cela fait 75 % de trains par relevé."]

    expect(fabrications_in('La proportion est de 75 %.', sources)).to eq ['75 %']
  end

  it 'admet un pourcentage quand la source donne la proportion' do
    expect(fabrications_in('Le taux est de 42 %.', ['{"taux":0.42}'])).to be_empty
  end

  it 'admet le nombre d’éléments d’une liste rendue par un outil' do
    expect(fabrications_in('3 gares sont calmes, 4 sont perturbées.', ['{"quiet_stations":["Colmar","Saverne","Metz"]}'])).to eq ['4']
  end

  it 'lit en entier un nombre à séparateur de milliers, quel que soit l’espace employé' do
    sources = ['{"total":122543,"trains":4104}']

    expect(fabrications_in("122 543 relevés, 4 104 trains et 12 300 services.", sources)).to eq ["12 300".tr(" ", ' ')]
  end

  it 'ne prend pas le numéro d’une ligne de liste pour un nombre' do
    expect(fabrications_in("1. Strasbourg\n### 7. Saverne")).to be_empty
  end

  it 'ne prend pas pour un nom un mot à majuscule en tête de phrase, après deux-points ou en tête de cellule' do
    expect(fabrications_in("Voici la liste. Elle est courte : Pendant ce mois.\n| Gare | Relevés |\n- **Total** : 12")).to be_empty
  end

  it 'contrôle un nom écrit tout en capitales où qu’il soit dans la phrase' do
    expect(fabrications_in('COLMAR est la gare suivante.')).to eq ['COLMAR']
  end

  it 'admet le vocabulaire de l’application, les jours et les mois' do
    expect(fabrications_in('Sur la page Perturbations de Disturbances, les trains TER et Fluo du Grand Est, un Lundi de Novembre.')).to be_empty
  end

  it 'admet un nom composé dont chaque partie vient des sources, écrit avec d’autres traits ou accents' do
    sources = ['{"filters":{"stations":["Chalons en Champagne","Saint-Dié-des-Vosges"]}}']

    expect(fabrications_in('Les gares de Châlons-en-Champagne et de Saint Dié des Vosges sont retenues.', sources)).to be_empty
  end
end
