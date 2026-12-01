# ISC-1179 (#1186) — LA RÉPONSE DE L'AUTEUR REPART VERS L'ISSUE, MOT POUR MOT.
#
# L'autre moitié du relais. Quand Nova a posé la question de l'agent nocturne
# sur la demande et que la personne répond, sa réponse doit atteindre l'issue —
# sans quoi l'agent attend une information qui est arrivée, mais ailleurs.
#
# ── MOT POUR MOT, ET C'EST UNE RÈGLE ─────────────────────────────────────────
# Le texte de la personne part TEL QUEL, entre guillemets. Il n'est ni résumé,
# ni reformulé, ni « clarifié » par un modèle : c'est précisément sa réponse
# qui manquait, et une réponse reformulée est une réponse qu'on ne peut plus
# vérifier. Le seul traitement est une troncature de politesse et la citation.
#
# ── ET POURQUOI `agent:ready` N'EST PAS POSÉ ICI ─────────────────────────────
# Une réponse d'auteur ne dit pas que l'issue est redevenue complète — elle dit
# qu'une information est arrivée. Décider que le travail peut reprendre est un
# geste de bâtisseur : c'est le bouton « Relancer la fabrication » (ISC-1179),
# et rien d'automatique ne le remplace.
class BuilderRelayJob < BuilderGithubJob
  MAX_CITATION = 4_000

  def perform(builder_request_id, comment_id)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.github_issue_number.blank? || !demande.question_en_attente?

    commentaire = Recording.find_by(id: comment_id) or return
    auteur = commentaire.creator
    return if auteur.nil? || auteur.ai?

    avec_garde(demande, :relay_answer) { poster(demande, commentaire, auteur) }
  end

  private

  def poster(demande, commentaire, auteur)
    texte = commentaire.recordable&.body&.to_plain_text.to_s.strip
    return if texte.blank?

    github.comment_issue(demande.github_issue_number,
                         I18n.t("builder.github.answer_issue_comment",
                                name: auteur.display_name,
                                text: texte.truncate(MAX_CITATION)))
    demande.recording.record_event!(actor: User.nova, action: BuilderRequest::EVENT_ANSWER_RELAYED,
                                    details: { comment_id: commentaire.id })
  end
end
