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

    # La corbeille du hub est en React (`/app/hub/reglages/trash`) : projets entiers et éléments, restauration,
    # limite des 200 plus récents. La page v1 y redirige après la garde admin ; « Restaurer » un projet (PATCH) reste servi.
    def index
      return if redirige_vers_react

      @trashed = Recording.visible_to(Current.user, current_hub)
                          .where(status: "trashed")
                          .preload(:bucket, :creator, :recordable)
                          .order(trashed_at: :desc, id: :desc)
                          .limit(PER_PAGE)
      # #807 — les PROJETS corbeillés. Ils ne peuvent pas passer par
      # `Recording.visible_to` (un projet n'est pas un recording, et le scope les
      # exclut désormais avec tout leur contenu) : c'est cet écran, et lui seul,
      # qui les retrouve.
      @trashed_projects = current_hub.projects.trashed
                                     .includes(:pole, :folder)
                                     .order(trashed_at: :desc, id: :desc)
                                     .limit(PER_PAGE)
    end

    # #807 — remettre un projet en service. `Project#restore!` rend le statut ET
    # efface `trashed_at`, ce qui le sort de la file de purge du même geste.
    def restore_project
      projet = current_hub.projects.trashed.find(params[:id])
      projet.restore!
      redirect_to hub_settings_trash_path, notice: t("flash.projects.restored", name: projet.name)
    end
  end
end
