require 'rails_helper'
require_relative '../support/simulated_mistral'

RSpec.describe MistralChat do
  include SimulatedMistral

  before { model_answering(text_response('Bonjour.')) }

  it "ne parle qu'au point d'accès européen de Mistral (critique)" do
    described_class.call.ask('Bonjour')

    expect(a_request(:post, SimulatedMistral::MODEL_URL)).to have_been_made.once
  end

  it 'envoie la clé de la variable MISTRAL_AI_API_KEY, et rien sans elle' do
    described_class.call.ask('Bonjour')
    expect(a_request(:post, SimulatedMistral::MODEL_URL).with(headers: { 'Authorization' => 'Bearer cle-de-test' })).to have_been_made

    ENV.delete('MISTRAL_AI_API_KEY')
    expect(described_class.configured?).to be false
    expect { described_class.call }.to raise_error(KeyError)
  end

  it 'part à température nulle avec top_p à un, que Mistral exige ensemble' do
    described_class.call.ask('Bonjour')

    expect(sent_requests.first).to include('temperature' => 0, 'top_p' => 1)
  end

  it 'demande le modèle par défaut, ou celui qui est donné' do
    described_class.call.ask('Bonjour')
    described_class.call('mistral-large-4').ask('Bonjour')

    expect(sent_requests.map { |request| request['model'] }).to eq [MistralChat::MODEL, 'mistral-large-4']
  end
end
