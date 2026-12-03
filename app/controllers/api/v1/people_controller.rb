module Api
  module V1
    # ISC-395 — « people » d'un projet : qui y participe, ajouter, retirer.
    # Bornage : les MEMBRES DU HUB seulement (un ProjectMembership vers un
    # étranger serait une porte dérobée d'accès), et jamais son propre retrait
    # en dernier départ silencieux — le web garde ses règles, l'API les appelle.
    class PeopleController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        project = accessible_projects.find(params[:project_id])
        people = project.project_memberships.includes(:user).map { |pm|
          { id: pm.user_id, name: pm.user.full_name, # #1063 (ISC-968 c) — nom complet
            first_name: pm.user.first_name, last_name: pm.user.last_name,
            email: pm.user.email_address }
        }
        render json: { people: people, access: project.access }
      end

      def create
        project = accessible_projects.find(params[:project_id])
        user = current_hub_user!(params.require(:user_id))
        return if performed?
        project.project_memberships.find_or_create_by!(user: user)
        render json: { added: user.id }, status: :created
      end

      def destroy
        project = accessible_projects.find(params[:project_id])
        membership = project.project_memberships.find_by(user_id: params[:id])
        return render_error("not_a_member", :not_found) unless membership

        # Les gardes de l'écran (`ProjectMembershipsController#destroy`), dans le
        # même ordre : un projet ne reste jamais sans humain, et l'on ne retire
        # que soi-même — sauf admin du hub.
        if project.last_human_member?(membership.user)
          return render_error("last_member", :unprocessable_content)
        end
        unless membership.user_id == Current.user.id || Current.user.memberships.exists?(hub: Current.hub, role: "admin")
          return render_error("not_allowed", :forbidden)
        end
        # C0: it keeps a human « Admin du projet ».
        return render_error("last_project_admin", :unprocessable_content) if project.last_human_admin?(membership.user)

        # #1021 (ISC-862) — même règle qu'à l'écran : tant qu'un groupe lié porte
        # la personne, le retrait individuel ne ferme rien. La garde vit au
        # MODÈLE (`ProjectMembership`) ; l'API la traduit en code d'erreur
        # nommé plutôt qu'en 422 générique.
        porteurs = project.groupes_porteurs(membership.user).pluck(:name)
        if porteurs.any?
          return render_error("carried_by_groups", :unprocessable_content, groups: porteurs)
        end

        membership.destroy!
        head :no_content
      end

      private

      # L'utilisateur DOIT être membre du hub courant : on ne rend pas 404 sur
      # l'id d'un autre hub par accident, on refuse par principe (isolation).
      def current_hub_user!(user_id)
        user = User.joins(:memberships).where(memberships: { hub_id: Current.hub.id }).find_by(id: user_id)
        render_error("user_not_in_hub", :unprocessable_content) unless user
        user
      end
    end
  end
end
