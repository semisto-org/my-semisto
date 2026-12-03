# ISC-1179 (#1186) — LA QUESTION DE L'AGENT NOCTURNE, DANS LES MOTS DE L'AUTEUR.
#
# L'agent nocturne qui bute pose sa question sur l'issue, en langage
# d'ingénieur, et attend. La personne qui a déposé la demande ne lit pas les
# issues GitHub — elle n'y a même pas accès. Sans ce relais, `agent:needs-info`
# est un cul-de-sac : la seule façon d'en sortir était qu'un humain remarque
# l'étiquette, lise la question, retrouve l'auteur et la lui traduise.
#
# ── LE SILENCE EST UNE RÉPONSE VALIDE ────────────────────────────────────────
# Beaucoup de commentaires d'agent n'appellent RIEN de l'auteur (« la suite est
# rouge sur un défaut préexistant », « je reprends demain »). Les relayer
# apprendrait à la personne à ignorer ce que Nova lui écrit — exactement ce
# qu'on veut éviter. Nova répond `[SILENCE]` (la sentinelle de #753, inchangée),
# rien n'est posté, et le commentaire brut part dans `builder_notes` pour les
# bâtisseurs.
class BuilderQuestionRelayJob < BuilderGithubJob
  def perform(builder_request_id, github_comment_id, corps)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.recording.nil? || corps.blank?
    # IDEMPOTENT : ce commentaire-là a-t-il déjà été traité ? L'événement porte
    # son identifiant GitHub, donc un rejeu de la file ne repose rien.
    return if deja_traite?(demande, github_comment_id)

    avec_garde(demande, :relay_question) { relayer(demande, github_comment_id, corps) }
  end

  private

  def deja_traite?(demande, github_comment_id)
    demande.recording.events
           .where(action: BuilderRequest::EVENT_QUESTION_RELAYED)
           .any? { |e| e.details.is_a?(Hash) && e.details["github_comment_id"].to_s == github_comment_id.to_s }
  end

  def relayer(demande, github_comment_id, corps)
    texte = traduire(demande, corps)
    if silence?(texte)
      demande.note_interne!(I18n.t("builder.github.technical_note", comment: corps.to_s.truncate(1_000)))
      return
    end

    # `summon: false` : ce commentaire est écrit PAR Nova — la convoquer sur son
    # propre message la ferait se répondre à elle-même (garde-fou b d'ISC-1172).
    demande.recording.comment!(creator: User.nova, summon: false, body: NovaHtml.format(texte))
    demande.recording.record_event!(actor: User.nova, action: BuilderRequest::EVENT_QUESTION_RELAYED,
                                    details: { github_comment_id: github_comment_id })
  end

  def silence?(texte)
    texte.blank? || texte.to_s.strip == NovaBrain::SILENCE ||
      BuilderIssueDrafter.echecs.include?(texte.to_s.strip)
  end

  def traduire(demande, corps)
    NovaBrain.respond(prompt: prompt(demande, corps), context: "",
                      hub: Hub.product!, project: Project.builder, actor: User.nova,
                      extra_system: NovaBuilderVoice.prompt, task: "relay")
  end

  def prompt(demande, corps)
    <<~TXT.strip
      L'équipe qui fabrique a écrit ceci sur le travail en cours pour la demande
      « #{demande.recording&.title} » :

      «#{" "}#{corps.to_s.truncate(4_000)} »

      Si ce message DEMANDE quelque chose à la personne qui a déposé la demande (une
      précision, un choix, un exemple), écris-lui sa question dans ses mots à elle,
      en commençant par « L'équipe a une question pour avancer : ». Une seule question.
      Signe « Nova », seul sur sa ligne.

      Si ce message n'appelle RIEN d'elle (un point d'avancement, une note technique,
      une difficulté interne), réponds EXACTEMENT #{NovaBrain::SILENCE} et rien d'autre.
    TXT
  end
end
