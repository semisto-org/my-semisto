module HubSettings
  # « View everything in the trash » — leur écran d'Adminland. Chez nous, la
  # corbeille n'existait que PAR PROJET : un document jeté dans un projet où l'on
  # ne va jamais était introuvable, alors que rien n'est réellement supprimé.
  #
  # Réservé aux admins du hub, comme le leur. Le périmètre passe quand même par
  # `Recording.visible_to` : la règle d'accès vit sur la spine, une seconde
  # écriture ici finirait par diverger — et `visible_to` accorde déjà tout le hub
  # à un admin, exactement ce que cet écran doit montrer.
  class TrashController < BaseController
    PER_PAGE = 200

    # La corbeille du hub est en React (`/app/hub/settings/trash`) : projets entiers et éléments, restauration,
    # limite des 200 plus récents. La page v1 y redirige après la garde admin ; « Restaurer » un projet (PATCH) reste servi.
    def index
      redirige_vers_react
    end

    # #807 — remettre un projet en service. `Project#restore!` rend le statut ET
    # efface `trashed_at`, ce qui le sort de la file de purge du même geste.
    def restore_project
      project = current_hub.projects.trashed.find(params[:id])
      project.restore!
      redirect_to hub_settings_trash_path, notice: t("flash.projects.restored", name: project.name)
    end
  end
end
