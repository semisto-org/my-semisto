module Api
  module V1
    # v2 (C7) : les réglages simples et les intégrations du hub en React
    # (`/app/hub/settings`, `/app/hub/settings/{language,finances,taxes,welcome-screen,google-calendar,nova,api-tokens}`).
    #
    # Même garde que `/hub_settings` et que C5 : le scope `projecto` et les
    # ADMINS du hub courant (403 `forbidden` sinon). Les lectures rendent la
    # navigation des réglages et l'état de chaque écran ; les écritures passent
    # par `/hub_settings/…` (mêmes méthodes de modèle que la v1), sauf la
    # révocation d'un jeton API, qui n'avait pas d'API : `ApiToken#revoke!`,
    # cherché dans les jetons de CE hub (un jeton d'un autre hub est un 404).
    # On ne rend jamais rien du secret d'un jeton : son nom, sa personne, ses
    # scopes et ses dates.
    #
    # « Réassigner le travail de quelqu'un » (`reassign`) : l'écran lit les
    # personnes, les projets et le décompte, puis applique `MassReassignment`.
    # Comme `POST /hub_settings/reassignments`, il reste ouvert à un jeton
    # Bearer d'admin (l'MCP s'en sert). Un projet demandé mais introuvable
    # (autre hub, archivé, modèle) est un refus : jamais « tous les projets ».
    #
    # Révoquer un jeton est un geste de l'écran (`require_screen!`) : un jeton
    # Bearer, même d'un admin, ne s'en sert pas.
    class MyHubSettingsController < Api::V1::HubSettings::BaseController
      before_action :require_screen!, only: :revoke_api_token

      # « Général » : les tuiles de la navigation, avec l'état de chacune.
      def overview
        render json: { hub_settings_overview: frame.merge(HubSettingsOverview.new(hub: current_hub).as_json) }
      end

      def simple
        render json: { hub_simple_settings: frame.merge(view.simple) }
      end

      # The shared mailboxes of the Mail space (`/app/hub/settings/mailboxes`).
      def mailboxes
        render json: { hub_mailboxes: frame.merge(HubMailboxes.new(hub: current_hub).as_json) }
      end

      # The hub's team in Semisto Terranova (`/app/hub/settings/terranova`).
      def terranova
        render json: { hub_terranova: frame.merge(HubTerranova.new(hub: current_hub).as_json) }
      end

      def nova
        render json: { hub_nova_settings: frame.merge(view.nova) }
      end

      # La consommation de Nova du hub courant (v1 : Adminland, « Nova :
      # consommation de tokens »), sur une plage `start_date`/`end_date`.
      def nova_usage
        report = NovaUsageReport.new(hub: current_hub, start_date: params[:start_date], end_date: params[:end_date])
        render json: { hub_nova_usage: frame.merge(report.as_json) }
      end

      # Adminland (v1 `adminland/dashboard#index`) : les chiffres du hub courant,
      # ses administrateurs, et si la personne est superadmin (la porte vers le
      # réseau des hubs). Admins du hub, comme `require_admin` de la v1.
      def adminland
        admins = current_hub.memberships.where(role: "admin").includes(:user).map(&:user).sort_by(&:display_name)
        render json: { hub_adminland: frame.merge(
          members_count: current_hub.memberships.count,
          projects_count: current_hub.projects.count,
          admins: admins.map { |u| { id: u.id, display_name: u.display_name } },
          superadmin: Current.user.superadmin?
        ) }
      end

      def api_tokens
        render json: { hub_api_tokens: frame.merge(view.api_tokens) }
      end

      def revoke_api_token
        token = ApiToken.where(hub: current_hub).find(params[:id])
        token.revoke! unless token.revoked_at?
        render json: { token: view.api_token(token) }
      end

      def reassign
        render json: { hub_reassignment: frame.merge(reassignment_page.as_json(person: person, project: project)) }
      end

      def apply_reassignment
        page = reassignment_page
        target = page.find_person(params[:target_id])
        gesture = page.build(person: person, project: project, action: params[:mass_action], target: target)
        unless person && (project || params[:project_id].blank?) && gesture.valid?
          return render_error("invalid_reassignment", :unprocessable_content, message: I18n.t("ui.reassign_invalid"))
        end

        touched = gesture.apply!
        total = touched.values.sum
        render json: { hub_reassignment: page.as_json(person: person, project: project)
                                             .merge(touched: total, message: I18n.t("ui.reassign_done", count: total, person: person.display_name)) }
      end

      private

      def reassignment_page = @reassignment_page ||= HubReassignmentPage.new(hub: current_hub, actor: Current.user)
      def person = @person ||= reassignment_page.find_person(params[:person_id])
      def project = @project ||= reassignment_page.find_project(params[:project_id])

      def view = @view ||= HubSimpleSettings.new(hub: current_hub, welcome_address: welcome_url)

      # La navigation des réglages (C5, `HubSettingsView#cadre`).
      def frame = HubSettingsView.new(hub: current_hub, lecteur: Current.user).cadre
    end
  end
end
