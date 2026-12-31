module Projects
  # #1021 (ISC-860) — LIER / DÉLIER un groupe du hub à ce projet.
  #
  # Le contrôleur ne fait que traduire un geste : toute la mécanique (créer les
  # appartenances dérivées, retirer celles que plus aucun groupe ne porte, garder
  # un humain dans le projet) vit dans `ProjectGroup`. C'est ce qui permet à
  # l'API, à l'écran des Paramètres du hub et à l'import de partager la MÊME
  # règle sans qu'aucun ne la réécrive.
  #
  # `:id` est l'id du GROUPE, pas de la liaison : c'est le groupe qu'on délie, et
  # l'écran (comme l'API) n'a jamais besoin de connaître l'id de la jointure.
  class ProjectGroupsController < ApplicationController
    before_action :require_hub
    before_action :set_project
    before_action :require_manage!

    def create
      # Isolation stricte : la requête PART du hub — un groupe d'un autre hub
      # n'est pas refusé par un garde ajouté après coup, il n'existe simplement
      # pas ici (404). Le modèle ferme la même porte pour l'API et l'import.
      group = current_hub.groups.find(params[:group_id])
      ProjectGroup.link!(project: @project, group: group)
      redirect_to project_people_path(@project), notice: t("flash.project_groups.linked", name: group.name)
    rescue ActiveRecord::RecordInvalid => e
      redirect_to project_people_path(@project), alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      link = @project.project_groups.find_by!(group_id: params[:id])
      name = link.group.name
      if link.destroy
        redirect_to project_people_path(@project), notice: t("flash.project_groups.unlinked", name: name)
      else
        redirect_to project_people_path(@project), alert: link.errors.full_messages.to_sentence
      end
    end

    private

    def set_project
      @project = current_hub.projects.find(params[:project_id])
      head :not_found unless visible?(@project)
    end

    def visible?(project)
      project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
    end

    def require_manage!
      redirect_to project_people_path(@project), alert: t("flash.project_people.not_allowed") unless current_membership&.admin?
    end
  end
end
