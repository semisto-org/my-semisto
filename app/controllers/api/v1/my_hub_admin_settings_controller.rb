module Api
  module V1
    # v2 (C5) : les Réglages du hub en React (`/app/hub/settings/people` et
    # `/app/hub/settings/groups`), les jumeaux des écrans v1
    # `HubSettings::PeopleController` et `HubSettings::GroupsController`.
    #
    # Même garde que la v1 et que `/hub_settings` : le scope `projecto` et les
    # ADMINS du hub courant (403 `forbidden` sinon). Chaque personne se cherche
    # par `current_hub.memberships`, si bien qu'une adhésion d'un autre hub est
    # un 404 et jamais une écriture.
    #
    # Les gestes déjà dans l'API restent sous `/hub_settings` (rôle, retirer,
    # inviter, « dans quels projets ? », retirer l'avatar, groupes). Ici, ce qui
    # manquait à l'écran, chaque fois par la MÊME méthode que la v1 :
    #   • les lentilles d'une personne → `InterfaceGrant.grant_from_hub` /
    #     `#remove_from_hub!` (même grant tracé, même `Event`) ;
    #   • l'avatar posé par un admin → `User#update(avatar:)` (mêmes bornes de
    #     type et de taille), l'image arrivant par `POST /direct_uploads` ;
    #   • C0 : le niveau Projets d'une personne (`Membership#projects_access`)
    #     et le rôle d'une personne dans un projet (`ProjectMembership#role`) ;
    #   • le lien de connexion → `PasswordsMailer.reset(from_admin: true)`. C'est
    #     une porte d'authentification : réservée à l'ÉCRAN (cookie de session),
    #     refusée à un jeton Bearer (403 `screen_only`), comme la v1 la gardait
    #     hors de l'API.
    class MyHubAdminSettingsController < Api::V1::HubSettings::BaseController
      before_action :set_membership, only: %i[grant_lens remove_lens avatar sign_in_link update_projects_access]
      # Un lien de connexion est un e-mail : trois par personne et par quart
      # d'heure suffisent, au-delà c'est un clic répété ou un envoi en boucle.
      rate_limit to: 3, within: 15.minutes, only: :sign_in_link,
                 by: -> { "hub-reglages-lien:#{Current.hub&.id}:#{params[:id]}" },
                 with: -> { render_error("too_many_requests", :too_many_requests) }

      def people
        render json: { hub_settings_people: view.framed.merge(view.people) }
      end

      def groups
        render json: { hub_settings_groups: view.framed.merge(view.groups) }
      end

      # C6 : l'organisation du hub. Les écritures restent celles de l'API
      # existante (`/hub_settings/poles`, `/hub_settings/tools`,
      # `/hub_settings/message_categories`, `/meeting_types`).
      def poles
        render json: { hub_settings_poles: view.framed.merge(view.poles) }
      end

      def tools
        render json: { hub_settings_tools: view.framed.merge(view.tools) }
      end

      def categories_messages
        render json: { hub_settings_categories: view.framed.merge(view.categories_messages) }
      end

      # v2 : les catégories des dépenses et des recettes, pour les admins du hub SANS la lentille
      # `administratio` (la v1 les leur ouvrait). Écritures : `/hub_settings/finance_categories`.
      def financial_categories
        render json: { hub_settings_financial_categories: view.framed.merge(view.financial_categories) }
      end

      def meeting_types
        render json: { hub_settings_meeting_types: view.framed.merge(view.meeting_types(request.host)) }
      end

      # C6 (partie B) : les projets du hub et les modèles. Écritures :
      # `/hub_settings/projects/{id}` (réglages en un geste, archiver,
      # désarchiver), `/hub_settings/templates` et `/hub_settings/todolist_templates`.
      def projects
        render json: { hub_settings_projects: view.framed.merge(view.projects) }
      end

      def templates
        render json: { hub_settings_templates: view.framed.merge(view.templates) }
      end

      def list_templates
        render json: { hub_settings_list_templates: view.framed.merge(view.list_templates) }
      end

      # C8 : the members' space. Semos outlets and vouchers write through
      # `/hub_settings/semos_outlets` and `/hub_settings/semos_redemptions`.
      def semos_outlets
        render json: { hub_settings_semos_outlets: view.framed.merge(view.semos_outlets) }
      end

      def marketplace
        render json: { hub_settings_marketplace: view.framed.merge(view.marketplace) }
      end

      # C8 (part B): the carnets. Writes through `/hub_settings/notebooks`,
      # `/hub_settings/notebook_team` and `/hub_settings/notebook_requests`.
      def notebooks
        render json: { hub_settings_notebooks: view.framed.merge(view.notebooks) }
      end

      def notebook_team
        render json: { hub_settings_notebook_team: view.framed.merge(view.notebook_team) }
      end

      def notebook_requests
        render json: { hub_settings_notebook_requests: view.framed.merge(view.notebook_requests) }
      end

      def grant_lens
        lens = params.require(:lens).to_s
        return render_error("unknown_lens", :unprocessable_content, allowed: InterfaceGrant::MANAGEABLE_FROM_HUB) unless manageable?(lens)

        grant = InterfaceGrant.grant_from_hub(hub: current_hub, user: @membership.user, interface: lens, by: Current.user)
        return render_error("already_granted", :unprocessable_content, messages: grant.errors.full_messages) unless grant.persisted?

        render json: { person: person }, status: :created
      end

      def remove_lens
        lens = params[:lens].to_s
        return render_error("unknown_lens", :unprocessable_content, allowed: InterfaceGrant::MANAGEABLE_FROM_HUB) unless manageable?(lens)

        grant = InterfaceGrant.governed_by(current_hub, @membership.user, lens)
        return render_error("not_granted", :not_found) if grant.nil?

        grant.remove_from_hub!(by: Current.user)
        render json: { person: person }
      end

      # `avatar` : le `signed_id` d'un envoi direct réservé par MOI pour CE hub.
      def avatar
        user = @membership.user
        blob = ApiDirectUpload.blob_for!(params.require(:avatar), user: Current.user, hub: current_hub)
        unless user.update(avatar: blob)
          return render_error("invalid_avatar", :unprocessable_content, messages: user.errors.full_messages)
        end

        render json: { person: person }
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      def sign_in_link
        return render_error("screen_only", :forbidden) unless @current_api_token.is_a?(SessionApiToken)

        PasswordsMailer.reset(@membership.user, from_admin: true).deliver_later
        render json: { sent_a: @membership.user.full_name }, status: :accepted
      end

      # C0 : « Ses projets » or « Tous les projets » for this person in this hub.
      def update_projects_access
        level = params.require(:projects_access).to_s
        unless Membership::PROJECTS_ACCESS_LEVELS.include?(level)
          return render_error("unknown_projects_access", :unprocessable_content, allowed: Membership::PROJECTS_ACCESS_LEVELS)
        end

        @membership.update!(projects_access: level)
        render json: { person: person }
      end

      # C0 : « Admin du projet » or « Membre ». Any project of the hub (a hub
      # admin manages every project, member or not); another hub's is a 404.
      def update_project_role
        role = params.require(:role).to_s
        return render_error("unknown_role", :unprocessable_content, allowed: ProjectMembership::ROLES) unless ProjectMembership::ROLES.include?(role)

        project = current_hub.projects.where(is_template: false).where.not(status: "trashed").find(params[:project_id])
        membership = project.project_memberships.find_by!(user_id: params[:user_id])
        unless membership.update(role: role)
          return render_error("last_project_admin", :unprocessable_content, messages: membership.errors.map(&:message))
        end

        render json: { project: view.project(project.reload) }
      end

      private

      def view = @view ||= HubSettingsView.new(hub: current_hub, reader: Current.user)

      def set_membership
        @membership = current_hub.memberships.find(params[:id])
      end

      def manageable?(lens) = InterfaceGrant::MANAGEABLE_FROM_HUB.include?(lens)

      def person = view.person(current_hub.memberships.includes(user: :interface_grants).find(@membership.id))
    end
  end
end
