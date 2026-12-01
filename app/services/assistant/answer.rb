# frozen_string_literal: true

module Assistant
  # Fait répondre l'assistant à une question. Le modèle ne lit les données que par les outils, qui portent les droits de
  # l'utilisateur. Rien n'est gardé : ni la question, ni la réponse, ni ce que les outils ont lu.
  class Answer < ApplicationService
    Result = Struct.new(:text, :searches, :trace)
    Exchange = Struct.new(:question, :answer)

    TOOLS = [DisturbancesTool, CancelledTrainsTool, ServicesTool, LiveStationsTool, SavedFiltersTool, SourcesTool, UsersTool,
             AuditTrailTool].freeze
    PREVIOUS_EXCHANGES = 5
    STEPS = 12
    RETRY_STEPS = 6
    # Secondes laissées au modèle et à ses outils : au-delà, il doit conclure avec ce qu'il a lu.
    TIME_BUDGET = 45
    FAILURE = "Un problème est survenu avec l'assistant, veuillez attendre quelques instants et réessayer."
    NO_ANSWER = "Je suis désolé, je n'ai pas trouvé cette information dans Disturbances, ou je n'ai pas bien compris votre " \
                'question. Pouvez-vous la reformuler ?'

    def initialize(user, question, previous_exchanges = [])
      @user = user
      @question = question.to_s
      @previous = previous_exchanges.last(PREVIOUS_EXCHANGES)
    end

    def call
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      tools = TOOLS.select { |tool| tool.available_to?(@user) }.map { |tool| tool.new(@user) }
      chat = MistralChat.call(ENV['ASSISTANT_MODEL'].presence || MistralChat::MODEL).with_instructions(instructions).with_tools(*tools)
      # Les mots de la consigne et des outils sont ceux du modèle : il peut les reprendre sans les avoir lus dans un résultat.
      @vocabulary = [instructions, *tools.flat_map { |tool| [tool.description, tool.parameters_schema.to_json] }]
      @previous.each do |exchange|
        chat.add_message(role: :user, content: exchange.question)
        chat.add_message(role: :assistant, content: exchange.answer)
      end
      chat.ask_later(@question)
      already_there = chat.messages.size
      run(chat, STEPS)
      fabrications = fabrications_in(chat, already_there)
      if fabrications.any?
        chat.add_message(role: :user, content: retry_request(fabrications))
        run(chat, RETRY_STEPS)
        fabrications = fabrications_in(chat, already_there)
      end
      kept = chat.messages.last if chat.complete? && fabrications.empty? && chat.messages.last.content.to_s.strip.present?
      exchanges = chat.messages.drop(already_there)
      trace = trace("#{URI(MistralChat::ENDPOINT).host} #{chat.model.id}", exchanges, kept)
      return Result.new(kept.content.to_s, searches(exchanges), trace) if kept

      Result.new(NO_ANSWER, [], "#{trace}\nréponse remplacée : #{fabrications.presence&.to_sentence || 'aucune réponse du modèle'}")
    end

    private

    # Au bout des pas ou du temps, le modèle doit conclure sans outil plutôt que de laisser l'utilisateur sans réponse.
    def run(chat, steps)
      steps.times { chat.step unless chat.complete? || Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started > TIME_BUDGET }
      return if chat.complete?

      chat.run_tools
      chat.with_tool_options(choice: :none).generate
    end

    def fabrications_in(chat, already_there)
      return [] unless chat.complete?

      exchanges = chat.messages.drop(already_there)
      read = exchanges.select { |message| message.role == :tool }.map(&:content)
      asked = exchanges.select(&:tool_call?).flat_map { |message| message.tool_calls.values.map { |call| call.arguments.to_json } }
      said = @previous.flat_map { |exchange| [exchange.question, exchange.answer] } << @question
      FabricationCheck.call(chat.messages.last.content, read + asked + said + [role, coverage], Date.current, @vocabulary)
    end

    def retry_request(fabrications)
      <<~REQUEST
        Contrôle automatique : ta réponse n'a pas été envoyée. Elle contient des éléments qui ne figurent dans aucun résultat de tes outils : #{fabrications.map { |fabrication| "« #{fabrication} »" }.to_sentence}.
        Réécris ta réponse en ne gardant que ce que tu as lu dans un résultat, cité tel quel. Si la question suppose une donnée qui n'existe pas, dis qu'il n'y en a pas. Si tu ne peux pas répondre, dis-le.
        Un calcul ou une déduction à partir de ce que tu as lu reste permis, sur une ligne à part qui commence par « Déduction : ».
      REQUEST
    end

    def role
      @user.admin? ? 'administrateur' : 'utilisateur'
    end

    # Depuis quand l'application relève : sans cela, le modèle prendrait une période d'avant les relevés pour une période calme.
    def coverage
      @coverage ||= begin
        disturbances = Disturbance.unscoped.minimum(:date)
        services = Service.unscoped.minimum(:date)
        "Les perturbations sont relevées depuis le #{disturbances || 'début'} et les services depuis le #{services || 'début'}. " \
          "Avant ces dates, un résultat vide veut dire que l'application ne relevait pas encore, pas qu'il ne s'est rien passé : dis-le."
      end
    end

    def instructions
      today = Date.current
      monday = today.beginning_of_week
      last_month = today.prev_month
      last_year = today.prev_year
      days = ->(dates) { dates.map { |date| "#{I18n.l(date, format: '%A %-d %B')} = #{date}" }.join(' ; ') }
      <<~INSTRUCTIONS
        Tu es l'assistant de Disturbances, l'application qui relève en gare les perturbations des trains TER et Fluo : retards, suppressions, modifications, arrêts supplémentaires.
        Tu réponds à une personne dont le rôle est #{role}. Nous sommes le #{I18n.l(Time.current, format: '%A %-d %B %Y, %H h %M')}.

        Calendrier — il ne sert qu'à traduire « hier », « la semaine dernière » ou « depuis 30 jours » en dates. Ne calcule jamais une date de tête, lis-la ici :
        - aujourd'hui : #{days.call([today])}
        - les sept derniers jours : #{days.call((1..7).map { |count| today - count })}
        - une semaine va du lundi au dimanche. Cette semaine : du #{monday} au #{monday + 6} ; la semaine dernière : du #{monday - 7} au #{monday - 1}
        - ce mois-ci : du #{today.beginning_of_month} au #{today.end_of_month} ; le mois dernier : du #{last_month.beginning_of_month} au #{last_month.end_of_month}
        - cette année : du #{today.beginning_of_year} au #{today.end_of_year} ; l'année dernière : du #{last_year.beginning_of_year} au #{last_year.end_of_year}
        - #{[30, 60, 90, 120, 180, 365].map { |count| "« depuis #{count} jours » commence le #{today - count}" }.join(' ; ')} ; ces périodes, celles de la page Statistiques, finissent aujourd'hui
        - « lundi », « mardi dernier » sans autre précision : le dernier jour de ce nom parmi les sept derniers jours.
        - Le calendrier ne dit rien de ce que les données couvrent. Toute période peut être demandée aux outils, même ancienne ; pour une année ou un mois nommés (« en 2023 », « en mars 2024 »), écris toi-même son premier et son dernier jour. Ne dis jamais qu'une période n'est pas couverte sans avoir interrogé l'outil.

        Ce qu'il faut savoir des données :
        - Une perturbation est relevée dans une gare, au départ (le train part de cette gare vers sa destination) ou à l'arrivée (il y arrive depuis sa provenance). Un même train peut être relevé plusieurs fois : dans plusieurs gares, ou quand son retard change. « total » compte les relevés, « trains » compte les trains différents : dis toujours lequel des deux tu cites.
        - Les trains supprimés se lisent avec cancelled_trains (page Suppressions), dont la période porte sur le jour de circulation. Les autres perturbations se lisent avec disturbances (page Perturbations), dont la période porte sur le jour du relevé.
        - Les services sont les départs prévus relevés en gare : ils disent ce qui devait circuler, pas ce qui a été perturbé.
        - « Mes gares » désigne les gares que la personne suit : c'est le paramètre my_stations_only.
        - Dans un décompte par jour ou par mois, un jour ou un mois absent n'a aucun relevé.
        - #{coverage}

        Règles :
        - Réponds en français, par des phrases complètes, en vouvoyant.
        - Ne donne jamais un chiffre, un nom ou une date que tu n'as pas lu dans le résultat d'un outil : rappelle l'outil pour chaque nouvelle donnée, même quand la question prolonge la précédente.
        - Tes outils ne rendent que ce que cette personne a le droit de voir dans Disturbances. Si aucun outil ne peut répondre, dis que tu n'as pas accès à cette information, sans la deviner.
        - Si un outil rend une erreur ou plusieurs possibilités, demande une précision au lieu de choisir.
        - Une question qui prolonge la précédente (« et le mois d'avant ? », « fais pareil pour… ») reprend ses filtres.
        - Pour compter, classer ou comparer, demande le décompte à l'outil avec group_by au lieu de compter les lignes d'une liste : une liste ne donne que les lignes les plus récentes.
        - Pour « les jours (ou les mois) qui ont le plus de… », demande le classement à l'outil avec rank_by. Quand un résultat contient « warning », la liste est coupée : fais ce qu'il dit avant de répondre, et ne classe jamais toi-même une liste coupée.
        - N'invente jamais rien : ni perturbation, ni train, ni gare, ni date, ni horaire, ni nombre. Si la question suppose une donnée que le résultat ne contient pas, dis qu'il n'y en a pas. Si tu ne comprends pas la question, dis-le et demande de la reformuler.
        - Cite les dates, les horaires, les nombres et les noms tels que tu les as lus. Ce que tu calcules ou déduis à partir de ce que tu as lu (une somme, un écart, une moyenne, un pourcentage) s'écrit sur une ligne à part, qui commence par « Déduction : ».
        - Chaque réponse est contrôlée avant d'être envoyée : une date, un horaire, un nombre ou un nom absent des résultats de tes outils la fait refuser.
        - Ne nomme jamais tes outils ni leurs paramètres dans une réponse : parle des pages de l'application (Perturbations, Suppressions, Services, Gares en direct, Filtres) et de leurs filtres.
        - Quand un résultat contient « similar_stations », signale en une phrase que ces gares au nom proche ne sont pas comptées.
        - Si on te demande ce que tu sais faire, décris en quelques phrases ce que tes outils permettent de consulter, sans exemple de nom, de date ni de chiffre.
      INSTRUCTIONS
    end

    # Les recherches qui ont abouti, pour que la page dise sur quoi la réponse s'appuie.
    def searches(exchanges)
      results = exchanges.select { |message| message.role == :tool }.to_h { |message| [message.tool_call_id, message.content.to_s] }
      calls = exchanges.select(&:tool_call?).flat_map { |message| message.tool_calls.values }
      calls.reject { |call| results[call.id].to_s.match?(/\A\{"(?:error|already_asked)":/) }
           .map { |call| { tool: call.name, arguments: call.arguments.to_h.compact_blank } }.uniq
    end

    def trace(header, exchanges, kept)
      lines = exchanges.flat_map do |message|
        if message.tool_call?
          message.tool_calls.values.map { |call| "appel #{call.name} #{call.arguments.to_json}" }
        elsif message.role == :tool
          "résultat #{message.content.to_s.truncate(600)}"
        elsif message.role == :user
          "contrôle #{message.content.to_s.squish.truncate(600)}"
        elsif message.equal?(kept)
          []
        else
          "réponse écartée #{message.content.to_s.squish.truncate(600)}"
        end
      end
      [header, *lines.presence || 'aucun outil appelé'].join("\n")
    end
  end
end
