# Un Mistral simulé pour les specs de l'assistant. Chaque requête au modèle reçoit la réponse suivante de la liste,
# la dernière indéfiniment, avec un identifiant d'appel d'outil propre à la requête comme le fait le vrai modèle.
# Les corps envoyés sont gardés dans sent_requests.
module SimulatedMistral
  # La seule adresse que WebMock laisse répondre : toute autre requête fait tomber le test.
  MODEL_URL = 'https://api.eu.mistral.ai/v1/chat/completions'.freeze
  VARIABLES = %w[MISTRAL_AI_API_KEY ASSISTANT_MODEL].freeze

  attr_reader :sent_requests

  # La clé du poste (fichier d'environnement local) ne doit ni servir ni manquer : marcher ici et casser ailleurs.
  def self.included(base)
    base.around do |example|
      initial = ENV.to_h.slice(*VARIABLES)
      ENV['MISTRAL_AI_API_KEY'] = 'cle-de-test'
      ENV.delete('ASSISTANT_MODEL')
      example.run
    ensure
      VARIABLES.each { |name| initial.key?(name) ? ENV[name] = initial[name] : ENV.delete(name) }
    end
  end

  def model_answering(*responses)
    @sent_requests = []
    stub_request(:post, MODEL_URL).to_return do |request|
      @sent_requests << JSON.parse(request.body)
      response = responses.size > 1 ? responses.shift : responses.first
      { status: 200, headers: { 'Content-Type' => 'application/json' },
        body: response.to_json.sub('call00001', format('call%05d', @sent_requests.size)) }
    end
  end

  def text_response(text)
    { id: 'reponse', model: 'mistral-medium-2604',
      choices: [{ index: 0, finish_reason: 'stop', message: { role: 'assistant', content: text } }],
      usage: { prompt_tokens: 150, completion_tokens: 12, total_tokens: 162 } }
  end

  def tool_call_response(tool, arguments = {})
    call = { id: 'call00001', type: 'function', function: { name: tool, arguments: arguments.to_json } }
    { id: 'appel-outil', model: 'mistral-medium-2604',
      choices: [{ index: 0, finish_reason: 'tool_calls', message: { role: 'assistant', content: '', tool_calls: [call] } }],
      usage: { prompt_tokens: 100, completion_tokens: 10, total_tokens: 110 } }
  end

  # Noms des outils décrits au modèle dans la première requête.
  def offered_tools
    sent_requests.first.fetch('tools', []).map { |tool| tool.dig('function', 'name') }
  end

  # Rôle et texte de chaque message d'une requête envoyée au modèle, la première par défaut.
  def sent_messages(request = sent_requests.first)
    request['messages'].map { |message| [message['role'], message['content']] }
  end
end
