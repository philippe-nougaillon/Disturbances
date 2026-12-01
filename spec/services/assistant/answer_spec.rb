require 'rails_helper'
require_relative '../../support/sample_records'
require_relative '../../support/simulated_mistral'

RSpec.describe Assistant::Answer do
  include ActiveSupport::Testing::TimeHelpers
  include SampleRecords
  include SimulatedMistral

  let(:question) { 'Combien de perturbations à Strasbourg ?' }
  let(:fabricated) { 'Le train 835099 a été supprimé à Colmar le 18 novembre 2026 à 9h00.' }
  let(:member) { create_user }
  let(:admin) { create_user(admin: true) }
  let(:strasbourg) { create_source(gare: 'Strasbourg', sens: 'Départ') }

  before do
    create_disturbance(source: strasbourg, train: '835001', destination: 'Mulhouse')
    create_disturbance(source: strasbourg, train: '835002', destination: 'Colmar')
  end

  def exchange(question, answer)
    described_class::Exchange.new(question, answer)
  end

  # ==================== TESTS CRITIQUES ====================
  # La question et ce que les outils ont lu partent chez un tiers : au seul point d'accès européen, dans la limite
  # du rôle de la personne, et sans que rien ne reste dans l'application.

  it "n'envoie la question qu'au point d'accès européen du modèle (critique)" do
    model_answering(text_response('Bonjour.'))

    described_class.call(member, question)

    expect(a_request(:post, SimulatedMistral::MODEL_URL)).to have_been_made.once
  end

  it 'ne propose à un utilisateur que les outils des pages qui lui sont ouvertes (critique)' do
    model_answering(text_response('Bonjour.'))

    described_class.call(member, question)

    expect(offered_tools).to match_array %w[disturbances cancelled_trains services live_stations saved_filters]
  end

  it 'propose en plus à un administrateur les sources, les utilisateurs et les audits (critique)' do
    model_answering(text_response('Bonjour.'))

    described_class.call(admin, question)

    expect(offered_tools).to match_array %w[disturbances cancelled_trains services live_stations saved_filters sources users audit_trail]
  end

  it "refuse à un utilisateur l'outil d'administration que le modèle appellerait quand même (critique)" do
    create_user(email: 'secret@example.test', nom: 'Confidentiel')
    model_answering(tool_call_response('users'), text_response("Je n'ai pas accès à cette information."))

    reply = described_class.call(member, 'Qui sont les utilisateurs ?')

    expect(sent_requests.to_json).not_to include('secret@example.test', 'Confidentiel')
    expect(reply.searches).to be_empty
  end

  it "ne dit au modèle ni le nom ni l'adresse de la personne, seulement son rôle (critique)" do
    model_answering(text_response('Bonjour.'))

    described_class.call(member, question)
    described_class.call(admin, question)

    expect(sent_requests.to_json).not_to include(member.email, member.nom, admin.email, admin.nom)
    expect(sent_messages(sent_requests.first).first.last).to include('dont le rôle est utilisateur')
    expect(sent_messages(sent_requests.last).first.last).to include('dont le rôle est administrateur')
  end

  it "n'enregistre rien : ni question, ni réponse, ni trace (critique)" do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg'), text_response('Il y a 2 relevés à Strasbourg.'))
    counts = -> { ActiveRecord::Base.connection.tables.sort.to_h { |table| [table, ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM #{table}")] } }
    member
    before = counts.call

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Il y a 2 relevés à Strasbourg.'
    expect(counts.call).to eq before
  end

  it "interrompt une suite d'appels d'outils sans fin, et rend le message de repli (critique)" do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq described_class::NO_ANSWER
    expect(a_request(:post, SimulatedMistral::MODEL_URL)).to have_been_made.times((described_class::STEPS / 2) + 1)
  end

  it "n'envoie pas une réponse qui cite ce qu'aucun outil n'a rendu : le modèle la refait (critique)" do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg'), text_response(fabricated),
                    text_response('Il y a 2 relevés à Strasbourg.'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Il y a 2 relevés à Strasbourg.'
    expect(sent_messages(sent_requests.last).last.last).to match(/« 18 novembre 2026 ».*« 9h00 ».*« 835099 »/)
    expect(reply.trace).to include('réponse écartée Le train 835099 a été supprimé à Colmar')
  end

  it 'remplace par le message de repli une réponse inventée deux fois de suite (critique)' do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg'), text_response(fabricated))

    reply = described_class.call(member, question)

    expect(reply.text).to eq described_class::NO_ANSWER
    expect(reply.searches).to be_empty
    expect(reply.trace).to match(/réponse remplacée : 18 novembre 2026.*835099/)
    expect(a_request(:post, SimulatedMistral::MODEL_URL)).to have_been_made.times(3)
  end

  # ==================== /TESTS CRITIQUES ====================

  it "rend la réponse du modèle avec la recherche faite et la trace de l'outil appelé" do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg', group_by: nil),
                    text_response('Il y a 2 relevés à Strasbourg, pour 2 trains.'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Il y a 2 relevés à Strasbourg, pour 2 trains.'
    expect(reply.searches).to eq [{ tool: 'disturbances', arguments: { 'station' => 'Strasbourg' } }]
    expect(reply.trace).to include('api.eu.mistral.ai mistral-medium-2604', 'appel disturbances {"station":"Strasbourg"', 'résultat {"total":2,"trains":2')
    expect(sent_messages(sent_requests.last).last).to match ['tool', a_string_including('"total":2', '"train":"835001"', '"train":"835002"')]
  end

  it "ne compte pas parmi les recherches celles que l'outil a refusées" do
    model_answering(tool_call_response('disturbances', station: 'Marseille'), text_response('Je ne trouve pas la gare demandée.'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Je ne trouve pas la gare demandée.'
    expect(reply.searches).to be_empty
    expect(reply.trace).to include('introuvable parmi les gares connues')
  end

  it "dit dans la trace qu'aucun outil n'a été appelé quand le modèle répond seul" do
    model_answering(text_response('Bonjour.'))

    expect(described_class.call(member, 'Bonjour').trace).to include('aucun outil appelé')
  end

  it 'rejoue au modèle les échanges précédents avant la question, les cinq derniers seulement' do
    model_answering(text_response('Bonjour.'))
    previous = (1..7).map { |rank| exchange("Question #{rank}", "Réponse #{rank}") }

    described_class.call(member, 'Et à Colmar ?', previous)

    expect(sent_messages.drop(1)).to eq((3..7).flat_map { |rank| [['user', "Question #{rank}"], ['assistant', "Réponse #{rank}"]] } + [['user', 'Et à Colmar ?']])
  end

  it "laisse redire sans nouvel appel d'outil ce que l'assistant a déjà dit dans la conversation" do
    model_answering(text_response(fabricated))

    reply = described_class.call(member, 'Redites-moi cela.', [exchange('Et à Colmar ?', fabricated)])

    expect(reply.text).to eq fabricated
  end

  it 'donne au modèle la date de chaque jour, pour qu’il ne la calcule pas' do
    model_answering(text_response('Bonjour.'))

    travel_to(Time.zone.local(2026, 11, 17, 10, 0)) { described_class.call(member, question) }

    instructions = sent_messages.first.last
    expect(instructions).to include("aujourd'hui : mardi 17 novembre = 2026-11-17", 'lundi 16 novembre = 2026-11-16',
                                    'Cette semaine : du 2026-11-16 au 2026-11-22', 'la semaine dernière : du 2026-11-09 au 2026-11-15',
                                    'le mois dernier : du 2026-10-01 au 2026-10-31', "l'année dernière : du 2025-01-01 au 2025-12-31",
                                    '« depuis 30 jours » commence le 2026-10-18')
  end

  it "dit au modèle depuis quand l'application relève, et le laisse le redire" do
    Disturbance.find_by!(train: '835001').update_columns(date: '2026-01-30')
    create_service(date: Date.new(2026, 2, 3))
    model_answering(tool_call_response('disturbances', from: '2023-01-01', to: '2023-12-31'),
                    text_response("Aucun relevé en 2023 : l'application ne relève les perturbations que depuis le 30 janvier 2026."))

    reply = described_class.call(member, 'Combien de perturbations en 2023 ?')

    expect(sent_messages.first.last).to include('Les perturbations sont relevées depuis le 2026-01-30 et les services depuis le 2026-02-03.',
                                                'Le calendrier ne dit rien de ce que les données couvrent.')
    expect(reply.text).to start_with('Aucun relevé en 2023')
  end

  it 'laisse le modèle reprendre les mots de sa consigne et de ses outils, pas leurs exemples chiffrés' do
    model_answering(tool_call_response('disturbances', station: 'Strasbourg'),
                    text_response('Sur la page Perturbations, avec le filtre Cause annoncée, il y a 2 relevés à Strasbourg.'))

    expect(described_class.call(member, question).text).to include('filtre Cause annoncée')
  end

  it 'fait annoncer les déductions par le mot que le contrôle reconnaît' do
    model_answering(text_response('Bonjour.'))

    described_class.call(member, question)

    expect(sent_messages.first.last[/« (Déduction :) »/, 1]).to match(Assistant::FabricationCheck::DEDUCTION)
  end

  it 'fait conclure le modèle sans outil au bout des pas, et rend sa réponse' do
    model_answering(*([tool_call_response('disturbances', station: 'Strasbourg')] * (described_class::STEPS / 2)),
                    text_response('Il y a 2 relevés à Strasbourg.'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Il y a 2 relevés à Strasbourg.'
    expect(sent_requests.last['tool_choice']).to eq 'none'
  end

  it 'fait conclure le modèle sans outil quand le temps laissé est écoulé' do
    stub_const("#{described_class}::TIME_BUDGET", -1)
    model_answering(text_response('Je n’ai pas eu le temps de chercher.'))

    reply = described_class.call(member, question)

    expect(reply.text).to eq 'Je n’ai pas eu le temps de chercher.'
    expect(sent_requests.size).to eq 1
    expect(sent_requests.last['tool_choice']).to eq 'none'
  end

  it 'interroge le modèle réglé par ASSISTANT_MODEL, sinon celui par défaut' do
    model_answering(text_response('Bonjour.'))

    described_class.call(member, question)
    ENV['ASSISTANT_MODEL'] = 'mistral-large-2512'
    described_class.call(member, question)

    expect(sent_requests.map { |request| request['model'] }).to eq [MistralChat::MODEL, 'mistral-large-2512']
  end

  it 'laisse remonter la panne du modèle à qui pose la question' do
    stub_request(:post, SimulatedMistral::MODEL_URL).to_return(status: 401, headers: { 'Content-Type' => 'application/json' },
                                                               body: { message: 'Unauthorized' }.to_json)

    expect { described_class.call(member, question) }.to raise_error(RubyLLM::Error)
  end
end
