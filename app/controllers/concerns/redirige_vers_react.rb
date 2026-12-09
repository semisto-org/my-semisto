# La page v1 d'une action redirige vers son écran React (table `RedirectionReact`).
# À appeler APRÈS la garde et la recherche de l'élément : voir `RedirectionReact`.
module RedirigeVersReact
  extend ActiveSupport::Concern

  private

  def redirige_vers_react(id: nil, **retenus)
    # Un formulaire v1 gardé finit par `redirect_to index/show` avec un message
    # (flash) : cette page-ci redirige à son tour, et sans `keep` le message serait
    # jeté avant d'atteindre l'écran React (qui le lit dans la page de l'app).
    flash.keep
    redirect_to RedirectionReact.chemin("#{controller_path}##{action_name}", params, id: id, **retenus)
  end
end
