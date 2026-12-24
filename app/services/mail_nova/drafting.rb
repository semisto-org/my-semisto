module MailNova
  # An answer to the last email of a conversation, ready to be read again.
  class Drafting
    SOURCES = {
      "type" => "array", "items" => { "type" => "string", "enum" => MailNovaDraft::SOURCES },
      "description" => "D'où viennent les informations utilisées, en plus de l'email lui-même : academy (agenda de l'Academy), exchanges (échanges précédents), " \
                       "comments (commentaires de l'équipe), templates (réponses types), knowledge (savoirs de l'équipe). Vide si rien d'autre n'a servi."
    }.freeze

    HOW = <<~TXT.freeze
      Le brouillon répond au dernier email reçu, dans la langue de la personne, en la tutoyant ou en la vouvoyant comme elle le fait.
      Il commence par la salutation et finit par la formule de politesse, SANS signature ni prénom : l'app l'ajoute. Pas d'objet. Texte simple ; une liste à tirets (« - ») ou un mot en gras (**mot**) seulement quand la réponse y gagne, jamais de titres. Une adresse web s'écrit en entier, pour que la personne qui relit voie où elle mène.
      Court : une réponse directe à ce qui est demandé. Quand une information manque, laisse un trou visible entre crochets, par exemple [date à confirmer].
      Ne révèle rien d'interne : ni commentaires de l'équipe, ni échanges avec d'autres personnes, ni chiffres qui ne sont pas publics.
    TXT

    TOOL = {
      name: "write_draft",
      description: "Rend le brouillon de réponse.",
      input_schema: {
        type: "object", required: %w[body sources],
        properties: { "body" => { "type" => "string", "description" => "Le brouillon, sans signature." }, "sources" => SOURCES }
      }
    }.freeze

    def initialize(draft)
      @draft = draft
      @conversation = draft.mail_conversation
      @hub = @conversation.mailbox.hub
    end

    # The draft is written only if it is still wanted when the answer comes.
    def call
      answer = MailNova.ask(prompt, tool: TOOL, hub: @hub, by: @draft.asker, task: "mail_draft")
      body = MailNova.clean(answer["body"])
      raise NovaBrain::NoStructuredAnswer, "empty draft" if body.blank?

      MailNovaDraft.where(id: @draft.id, status: "working")
                   .update_all(status: "ready", body: body, sources: Array(answer["sources"]) & MailNovaDraft::SOURCES, updated_at: Time.current)
    end

    private

    def prompt
      [ "#{@draft.asker&.display_name || 'Un membre de l\'équipe'} te demande un brouillon de réponse à cette conversation.", HOW, personal, notes, Reading.new(@conversation), Templates.of(@conversation.mailbox), Agenda.new(@hub) ]
        .compact.join("\n\n")
    end

    def personal
      return unless @conversation.personal?

      "Cette boîte est personnelle : écris au nom de #{@draft.asker&.display_name}, à la première personne du singulier, sans parler pour Semisto si la conversation n'en parle pas."
    end

    def notes
      return if @draft.notes.blank?

      "Voici ce que cette personne a déjà dans l'éditeur : ses notes, ou une version à refaire. Garde ce qu'elle a voulu dire et écris-le mieux.\n<<<\n#{@draft.notes}\n>>>"
    end
  end
end
