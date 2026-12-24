module MailNova
  # Her answer to a comment that calls her: a summary, something found in the
  # mailboxes, and a draft when one is asked for.
  class Answering
    SEARCHES = 3
    ROUNDS = 3

    TOOL = {
      name: "answer_team",
      description: "Répond à l'équipe dans les commentaires, ou cherche d'abord dans le courrier.",
      input_schema: {
        type: "object",
        properties: {
          "search" => { "type" => "array", "items" => { "type" => "string" }, "maxItems" => SEARCHES,
                        "description" => "Recherches à lancer dans toutes les boîtes partagées AVANT de répondre, quelques mots chacune (un nom, un lieu, un sujet). Laisse alors les autres champs vides." },
          "answer" => { "type" => "string", "description" => "Ta réponse à l'équipe, en texte simple, courte." },
          "draft" => { "type" => "string", "description" => "Seulement si on te demande un brouillon ou une proposition de réponse : le texte à envoyer à la personne." },
          "sources" => Drafting::SOURCES
        }
      }
    }.freeze

    def initialize(comment, question:)
      @comment = comment
      @question = question
      @conversation = comment.mail_conversation
      @hub = @conversation.mailbox.hub
      @by = question.creator
    end

    def call
      found = []
      ROUNDS.times do |round|
        last = round == ROUNDS - 1
        answer = MailNova.ask(prompt(found, last), tool: TOOL, hub: @hub, by: @by, task: "mail_comment")
        searches = Array(answer["search"]).map { |q| q.to_s.squish }.compact_blank.first(SEARCHES)
        return finish(answer) if answer["answer"].present? || answer["draft"].present?
        break if last || searches.empty?

        found.concat(searches.map { |q| "Recherche « #{Reading.plain(q)} » :\n#{Reading.found(look_for(q))}" })
      end
      raise NovaBrain::NoStructuredAnswer, "no answer"
    end

    private

    def finish(answer)
      draft = MailNova.clean(answer["draft"])
      if draft.present?
        MailNovaDraft.keep!(@conversation, by: @by, body: draft, sources: Array(answer["sources"]) & MailNovaDraft::SOURCES)
      end
      text = MailNova.clean(answer["answer"]).presence || I18n.t("mail_nova.draft_ready")
      @comment.answer!(text.truncate(MailComment::BODY_MAX))
    end

    # With the eyes of the person who asks, their own mailbox left out.
    def look_for(query) = MailSpace.new(user: @by, hub: @hub).matching(query, limit: Reading::FOUND).where.not(id: @conversation.id)

    def prompt(found, last)
      [ "#{@by.display_name} t'appelle dans les commentaires d'une conversation. Sa demande :\n<<<\n#{@question.body}\n>>>",
        "Réponds à l'équipe dans `answer` : elle seule te lit. Pour un résumé, dis l'essentiel puis ce qui reste à décider. " \
        "Quand tu cites un échange trouvé, donne la personne, l'objet et la date.",
        "Si on te demande un brouillon, écris-le dans `draft` et dis dans `answer`, en une phrase, qu'il attend dans « Répondre ».\n#{Drafting::HOW}",
        "Tu ne peux ni envoyer, ni classer, ni modifier quoi que ce soit : si on te le demande, dis-le simplement.",
        Reading.new(@conversation), Templates.of(@conversation.mailbox), Agenda.new(@hub), *found, ("Ne cherche plus : réponds avec ce que tu as." if last) ].compact.join("\n\n")
    end
  end
end
