class AssistantController < ApplicationController
  QUESTION_LENGTH = 1_000

  before_action :is_user_authorized
  before_action :require_configuration

  # GET /assistant
  def show
    @exchanges = []
    @history = sign_history([])
  end

  # POST /assistant
  # Rien n'est enregistré : la conversation voyage dans la page, signée, et disparaît avec elle.
  def create
    previous = previous_exchanges
    question = params[:question].to_s.strip
    @exchanges = question.blank? ? [] : [exchange_for(question, previous)]
    kept = @exchanges.select { |exchange| exchange[:replayed] }.map { |exchange| exchange.values_at(:question, :answer) }
    @history = sign_history(previous.map(&:to_a) + kept)

    respond_to do |format|
      format.turbo_stream
      format.html { render :show }
    end
  end

  private

    def exchange_for(question, previous)
      if question.length > QUESTION_LENGTH
        return { question: question.truncate(QUESTION_LENGTH), searches: [],
                 answer: "Votre question est trop longue : #{QUESTION_LENGTH} caractères au plus." }
      end

      result = Assistant::Answer.call(current_user, question, previous)
      { question: question, answer: result.text, searches: result.searches, replayed: true }
    rescue StandardError => e
      # La question n'est écrite nulle part : seule la nature de la panne est tracée et signalée.
      Rails.logger.error("Assistant : #{e.class} (#{e.message.to_s.truncate(300)})")
      ExceptionNotifier.notify_exception(e, env: request.env)
      { question: question, answer: Assistant::Answer::FAILURE, searches: [] }
    end

    # Les échanges précédents, tels que cette application les a signés : un historique retouché est ignoré.
    def previous_exchanges
      stored = history_verifier.verified(params[:history].to_s)
      pairs = stored ? JSON.parse(stored) : []
      pairs.last(Assistant::Answer::PREVIOUS_EXCHANGES).map { |question, answer| Assistant::Answer::Exchange.new(question.to_s, answer.to_s) }
    rescue JSON::ParserError
      []
    end

    def sign_history(pairs)
      history_verifier.generate(pairs.last(Assistant::Answer::PREVIOUS_EXCHANGES).to_json)
    end

    def history_verifier
      Rails.application.message_verifier(:assistant_history)
    end

    def is_user_authorized
      authorize :assistant
    end

    def require_configuration
      return if MistralChat.configured?

      redirect_to root_path, alert: "L'assistant n'est pas configuré sur ce serveur."
    end
end
