# La page v1 d'une action redirige vers son écran React (table `RedirectionReact`).
# À appeler APRÈS la garde et la recherche de l'élément : voir `RedirectionReact`.
#
# Rend vrai quand la redirection est partie, faux quand elle n'est pas possible
# (voir `redirection_react_possible?`) : l'action continue alors et sert sa page v1.
# D'où la forme `return if redirige_vers_react(...)`.
module RedirigeVersReact
  extend ActiveSupport::Concern

  private

  def redirige_vers_react(id: nil, **retenus)
    return false unless redirection_react_possible?

    # Un formulaire v1 gardé finit par `redirect_to index/show` avec un message
    # (flash) : cette page-ci redirige à son tour, et sans `keep` le message serait
    # jeté avant d'atteindre l'écran React (qui le lit dans la page de l'app).
    flash.keep
    redirect_to RedirectionReact.chemin("#{controller_path}##{action_name}", params, id: id, **retenus)
    true
  end

  # Par défaut, toute page v1 peut renvoyer vers l'app. Un contrôleur dont l'hôte
  # ne sert pas l'app (le portail sur son adresse dédiée) le redéfinit.
  def redirection_react_possible? = true
end
