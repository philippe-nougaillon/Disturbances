# frozen_string_literal: true

# La seule porte de l'application vers Mistral : une conversation RubyLLM sur le point d'accès européen.
class MistralChat < ApplicationService
  ENDPOINT = 'https://api.eu.mistral.ai/v1'
  MODEL = 'mistral-medium-2604'
  API_KEY = 'MISTRAL_AI_API_KEY'

  def self.configured?
    ENV[API_KEY].present?
  end

  def initialize(model = MODEL)
    @model = model
  end

  def call
    context = RubyLLM.context do |config|
      config.mistral_api_key = ENV.fetch(API_KEY)
      config.mistral_api_base = ENDPOINT
      # La question est posée pendant la requête web : un appel au modèle resté sans réponse est abandonné puis repris une
      # fois, pour ne pas retenir la page. Mesuré le 2026-12-01 : 2 s en moyenne, 7 s au plus pour les appels qui aboutissent.
      config.request_timeout = 20
      config.max_retries = 1
    end
    # Mistral refuse la température 0 sans top_p à 1 (« top_p must be 1 when using greedy sampling »).
    context.chat(model: @model, provider: :mistral).with_temperature(0).with_provider_options(top_p: 1)
  end
end
