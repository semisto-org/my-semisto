# ISC-1179 (#1186) — « RELANCER LA FABRICATION », ET SEULEMENT PAR CE BOUTON.
#
# `agent:needs-info` → `agent:ready` n'est JAMAIS automatique. Une réponse
# d'auteur dit qu'une information est arrivée ; elle ne dit pas que l'issue est
# redevenue assez complète pour qu'un agent y passe une nuit entière sans
# pouvoir demander quoi que ce soit. Quelqu'un doit lire, juger et décider — et
# ce quelqu'un est un bâtisseur, devant la fiche, après confirmation.
#
# Le job ne fait donc rien d'autre que le geste : retirer l'étiquette qui
# bloque, poser celle qui ouvre. La décision, elle, a déjà été prise.
class BuilderResumeJob < BuilderGithubJob
  def perform(builder_request_id, by_user_id = nil)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.github_issue_number.blank?

    avec_garde(demande, :resume) { relancer(demande, User.find_by(id: by_user_id)) }
  end

  private

  def relancer(demande, par)
    numero = demande.github_issue_number
    github.remove_label(numero, BuilderRequest::LABEL_NEEDS_INFO)
    github.remove_label(numero, BuilderRequest::LABEL_BLOCKED)
    github.add_labels(numero, [ BuilderRequest::LABEL_READY ])
    github.comment_issue(numero, I18n.t("builder.github.resumed_issue_comment",
                                        name: par&.display_name || User.nova.display_name,
                                        url: url_de(demande.recording)))
  end
end
