module Api
  module V1
    # v2 (C5) : les Réglages du hub en React (`/app/hub/reglages/personnes` et
    # `/app/hub/reglages/groupes`), les jumeaux des écrans v1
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
    #   • les lentilles d'une personne → `InterfaceGrant.accorder_depuis_hub` /
    #     `#retirer_depuis_hub!` (même grant tracé, même `Event`) ;
    #   • l'avatar posé par un admin → `User#update(avatar:)` (mêmes bornes de
    #     type et de taille), l'image arrivant par `POST /direct_uploads` ;
    #   • C0 : le niveau Projets d'une personne (`Membership#projects_access`)
    #     et le rôle d'une personne dans un projet (`ProjectMembership#role`) ;
    #   • le lien de connexion → `PasswordsMailer.reset(from_admin: true)`. C'est
    #     une porte d'authentification : réservée à l'ÉCRAN (cookie de session),
    #     refusée à un jeton Bearer (403 `screen_only`), comme la v1 la gardait
    #     hors de l'API.
    class MyHubReglagesController < Api::V1::HubSettings::BaseController
      before_action :set_membership, only: %i[accorder_lentille retirer_lentille avatar lien_connexion update_projects_access]
      # Un lien de connexion est un e-mail : trois par personne et par quart
      # d'heure suffisent, au-delà c'est un clic répété ou un envoi en boucle.
      rate_limit to: 3, within: 15.minutes, only: :lien_connexion,
                 by: -> { "hub-reglages-lien:#{Current.hub&.id}:#{params[:id]}" },
                 with: -> { render_error("too_many_requests", :too_many_requests) }

      def personnes
        render json: { hub_reglages_personnes: vue.cadre.merge(vue.personnes) }
      end

      def groupes
        render json: { hub_reglages_groupes: vue.cadre.merge(vue.groupes) }
      end

      # C6 : l'organisation du hub. Les écritures restent celles de l'API
      # existante (`/hub_settings/poles`, `/hub_settings/tools`,
      # `/hub_settings/message_categories`, `/meeting_types`).
      def poles
        render json: { hub_reglages_poles: vue.cadre.merge(vue.poles) }
      end

      def outils
        render json: { hub_reglages_outils: vue.cadre.merge(vue.outils) }
      end

      def categories_messages
        render json: { hub_reglages_categories: vue.cadre.merge(vue.categories_messages) }
      end

      # v2 : les catégories des dépenses et des recettes, pour les admins du hub SANS la lentille
      # `administratio` (la v1 les leur ouvrait). Écritures : `/hub_settings/finance_categories`.
      def categories_financieres
        render json: { hub_reglages_categories_financieres: vue.cadre.merge(vue.categories_financieres) }
      end

      def types_reunion
        render json: { hub_reglages_types_reunion: vue.cadre.merge(vue.types_reunion(request.host)) }
      end

      # C6 (partie B) : les projets du hub et les modèles. Écritures :
      # `/hub_settings/projects/{id}` (réglages en un geste, archiver,
      # désarchiver), `/hub_settings/templates` et `/hub_settings/todolist_templates`.
      def projets
        render json: { hub_reglages_projets: vue.cadre.merge(vue.projets) }
      end

      def modeles
        render json: { hub_reglages_modeles: vue.cadre.merge(vue.modeles) }
      end

      def modeles_listes
        render json: { hub_reglages_modeles_listes: vue.cadre.merge(vue.modeles_listes) }
      end

      # C8 : the members' space. Semos outlets and vouchers write through
      # `/hub_settings/semos_outlets` and `/hub_settings/semos_redemptions`.
      def semos_outlets
        render json: { hub_reglages_semos_outlets: vue.cadre.merge(vue.semos_outlets) }
      end

      def marketplace
        render json: { hub_reglages_marketplace: vue.cadre.merge(vue.marketplace) }
      end

      # C8 (part B): the carnets. Writes through `/hub_settings/notebooks`,
      # `/hub_settings/notebook_team` and `/hub_settings/notebook_requests`.
      def notebooks
        render json: { hub_reglages_notebooks: vue.cadre.merge(vue.notebooks) }
      end

      def notebook_team
        render json: { hub_reglages_notebook_team: vue.cadre.merge(vue.notebook_team) }
      end

      def notebook_requests
        render json: { hub_reglages_notebook_requests: vue.cadre.merge(vue.notebook_requests) }
      end

      def accorder_lentille
        lentille = params.require(:lentille).to_s
        return render_error("unknown_lens", :unprocessable_content, allowed: InterfaceGrant::GERABLES_DEPUIS_LE_HUB) unless gerable?(lentille)

        grant = InterfaceGrant.accorder_depuis_hub(hub: current_hub, user: @membership.user, interface: lentille, par: Current.user)
        return render_error("already_granted", :unprocessable_content, messages: grant.errors.full_messages) unless grant.persisted?

        render json: { personne: personne }, status: :created
      end

      def retirer_lentille
        lentille = params[:lentille].to_s
        return render_error("unknown_lens", :unprocessable_content, allowed: InterfaceGrant::GERABLES_DEPUIS_LE_HUB) unless gerable?(lentille)

        grant = InterfaceGrant.gouverne_par(current_hub, @membership.user, lentille)
        return render_error("not_granted", :not_found) if grant.nil?

        grant.retirer_depuis_hub!(par: Current.user)
        render json: { personne: personne }
      end

      # `avatar` : le `signed_id` d'un envoi direct réservé par MOI pour CE hub.
      def avatar
        user = @membership.user
        blob = ApiDirectUpload.blob_for!(params.require(:avatar), user: Current.user, hub: current_hub)
        unless user.update(avatar: blob)
          return render_error("invalid_avatar", :unprocessable_content, messages: user.errors.full_messages)
        end

        render json: { personne: personne }
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      def lien_connexion
        return render_error("screen_only", :forbidden) unless @current_api_token.is_a?(SessionApiToken)

        PasswordsMailer.reset(@membership.user, from_admin: true).deliver_later
        render json: { envoye_a: @membership.user.full_name }, status: :accepted
      end

      # C0 : « Ses projets » or « Tous les projets » for this person in this hub.
      def update_projects_access
        level = params.require(:projects_access).to_s
        unless Membership::PROJECTS_ACCESS_LEVELS.include?(level)
          return render_error("unknown_projects_access", :unprocessable_content, allowed: Membership::PROJECTS_ACCESS_LEVELS)
        end

        @membership.update!(projects_access: level)
        render json: { personne: personne }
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

        render json: { projet: vue.projet(project.reload) }
      end

      private

      def vue = @vue ||= HubReglagesVue.new(hub: current_hub, lecteur: Current.user)

      def set_membership
        @membership = current_hub.memberships.find(params[:id])
      end

      def gerable?(lentille) = InterfaceGrant::GERABLES_DEPUIS_LE_HUB.include?(lentille)

      def personne = vue.personne(current_hub.memberships.includes(user: :interface_grants).find(@membership.id))
    end
  end
end
