# ISC-1178 (#1186) — UN « NON » DE L'AUTEUR ROUVRE LE CHANTIER.
#
# « Résolu pour toi ? » n'a de valeur que si « non » fait quelque chose. Côté
# Builder, B4 rouvrait déjà la demande (`reopen_by_author!`) ; côté fabrication,
# l'issue restait fermée et étiquetée `agent:done` — c'est-à-dire que le seul
# endroit où le travail se reprend ne savait rien du refus.
#
# ── L'IDEMPOTENCE, SANS COLONNE NEUVE ────────────────────────────────────────
# Une issue déjà ouverte n'est pas rouverte une seconde fois (on lit son état
# avant), et un commentaire identique n'est pas reposté (on compare au DERNIER
# commentaire de l'issue). Deux lectures plutôt qu'un drapeau : le drapeau
# aurait dit ce qu'on croyait avoir fait, ces lectures disent ce qui est.
class BuilderReopenJob < BuilderGithubJob
  # Le mot de l'auteur, tel qu'il l'a écrit. Tronqué parce qu'un commentaire de
  # trois pages dans un titre d'issue ne se lit pas — mais jamais réécrit.
  MAX_CITATION = 1_000

  def perform(builder_request_id)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.github_issue_number.blank?

    avec_garde(demande, :reopen) { rouvrir(demande) }
  end

  private

  def rouvrir(demande)
    numero = demande.github_issue_number
    issue = github.issue(numero)
    return if issue.blank?

    github.reopen_issue(numero) if issue["state"] == "closed"
    commenter(demande, numero)
    github.add_labels(numero, [ BuilderRequest::LABEL_NEEDS_INFO ])
    github.remove_label(numero, BuilderRequest::LABEL_DONE)
  end

  def commenter(demande, numero)
    corps = I18n.t("builder.github.reopened_issue_comment",
                   name: demande.recording&.creator&.display_name,
                   comment: mot_de_lauteur(demande),
                   url: url_de(demande.recording))
    return if deja_poste?(numero, corps)

    github.comment_issue(numero, corps)
  end

  # Le dernier commentaire de l'issue suffit : si c'est le nôtre, à l'identique,
  # c'est que le job a déjà tourné. Comparer à TOUS les commentaires aurait
  # empêché une seconde réouverture légitime, six mois plus tard, avec les mêmes
  # mots.
  def deja_poste?(numero, corps)
    dernier = github.issue_comments(numero).last
    dernier.present? && dernier["body"].to_s.strip == corps.strip
  end

  # Le commentaire que l'auteur a écrit en disant « non » — c'est le dernier
  # commentaire qu'il a posé sur la demande. Absent (il a cliqué « non » sans
  # rien écrire) : on le dit, plutôt que d'inventer une raison.
  def mot_de_lauteur(demande)
    auteur = demande.recording&.creator or return I18n.t("builder.github.reopened_no_comment")

    dernier = demande.recording.comments.where(creator_id: auteur.id).order(:created_at).last
    texte = dernier&.recordable&.body&.to_plain_text.to_s.strip
    texte.presence&.truncate(MAX_CITATION) || I18n.t("builder.github.reopened_no_comment")
  end
end
