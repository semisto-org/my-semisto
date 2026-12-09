# La page v1 d'une action redirige vers son écran React (table `RedirectionReact`).
# À appeler APRÈS la garde et la recherche de l'élément : voir `RedirectionReact`.
module RedirigeVersReact
  extend ActiveSupport::Concern

  private

  def redirige_vers_react(id: nil)
    redirect_to RedirectionReact.chemin("#{controller_path}##{action_name}", params, id: id)
  end
end
