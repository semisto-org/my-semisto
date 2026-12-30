module Api
  module V1
    module Projects
      # #1021 (ISC-863) — LES GROUPES D'UN PROJET par l'API privée.
      #
      # Mandat API-first : tout geste de l'app existe à l'API. Lier un groupe
      # invite toutes ses personnes, le délier retire celles que plus aucun
      # groupe lié ne porte — et c'est le MODÈLE qui le fait, pas ce contrôleur.
      # C'est la preuve que la règle n'est pas dans une vue : retirer quelqu'un
      # d'un groupe par l'API lui ferme les mêmes projets que l'écran.
      #
      # `:id` est l'id du GROUPE (comme `people` où `:id` est l'id de la
      # personne) : l'id de la jointure ne sort jamais du modèle.
      class GroupsController < BaseController
        before_action -> { require_scope!(:projecto) }

        def index
          project = accessible_projects.find(params[:project_id])
          linked = project.project_groups.pluck(:group_id).to_set
          derived = project.project_memberships.derivees.pluck(:user_id).to_set

          groups = Current.hub.groups.order(:name).preload(:users).map { |group|
            {
              id: group.id, name: group.name, handle: group.handle,
              linked: linked.include?(group.id),
              members: group.users.size,
              # « combien de ses membres sont là PAR un groupe » : la seule
              # lecture honnête — une invitée en propre reste directe, même
              # quand ce groupe l'apporte aussi.
              derived_here: group.users.count { |u| derived.include?(u.id) }
            }
          }
          render json: { groups: groups }
        end

        def create
          project = accessible_projects.find(params[:project_id])
          return if performed? || !admin!
          group = Current.hub.groups.find(params.require(:group_id))

          link = ProjectGroup.lier!(project: project, group: group)
          render json: { linked: link.group_id, project_id: link.project_id,
                         members: project.reload.member_ids.size }, status: :created
        end

        def destroy
          project = accessible_projects.find(params[:project_id])
          return if performed? || !admin!
          link = project.project_groups.find_by(group_id: params[:id])
          return render_error("group_not_linked", :not_found) unless link

          # Le refus du dernier humain vient du MODÈLE (`ProjectGroup`) : l'API
          # le traduit, elle ne le réécrit pas.
          return head :no_content if link.destroy

          render_error("last_human_member", :unprocessable_content,
                       message: link.errors.full_messages.to_sentence)
        end

        private

        # Lier et délier changent les ACCÈS d'un projet : même bornage qu'à
        # l'écran (admin du hub courant).
        def admin!
          require_api_admin!
          !performed?
        end
      end
    end
  end
end
