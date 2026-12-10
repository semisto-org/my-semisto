module HubSettings
  # #812 — « et maintenant, dans quels projets ? ». Chez Basecamp, cette étape suit
  # l'invitation immédiatement, et elle n'est pas décorative : quelqu'un ajouté au
  # hub sans aucun projet ouvre une application vide et ne sait pas quoi en faire.
  # C'est le premier écran qu'il verra ; autant qu'il y ait quelque chose dedans.
  #
  # L'étape est toujours SAUTABLE — un « Plus tard » explicite plutôt qu'une
  # obligation : on invite parfois quelqu'un avant de savoir où le mettre.
  class InvitationAssignmentsController < BaseController
    def new
      @users = invited_users
      return redirect_to hub_settings_people_path if @users.empty?

      # L'étape « dans quels projets ? » est celle de l'écran React (`?affecter=`), pour les seuls membres du hub.
      return if redirige_vers_react(user_ids: @users.map(&:id).join(","))

      # Les projets où l'on peut mettre quelqu'un : ACTIFS et non-modèles. Un
      # projet archivé ou un modèle ne sont pas des endroits où l'on travaille.
      @projects = current_hub.projects.active.where(is_template: false).order(:name)
    end

    def create
      users = invited_users
      projects = HubInvitation.affecter!(hub: current_hub, users: users, project_ids: params[:project_ids])

      redirect_to hub_settings_people_path,
                  notice: t("flash.people.assigned",
                            people: t("ui.invite_people_count", count: users.size),
                            projects: t("ui.invite_projects_count", count: projects.size))
    end

    private

    # Bornés au HUB COURANT : un `user_ids` forgé ne peut désigner que des gens
    # qui sont déjà membres d'ici. Sans ça, cet écran deviendrait une porte pour
    # glisser n'importe quel compte du réseau dans les projets de ce hub.
    def invited_users = HubInvitation.membres(current_hub, params[:user_ids])
  end
end
