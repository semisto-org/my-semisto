module Api
  module V1
    # v2 : créer, corriger et trancher les missions des Food Forest Heroes, pour
    # les admins de hub, dans l'Espace Membre. Ce que font
    # `MySemisto::MissionsController` (`new`, `create`, `edit`, `update`) et
    # `MySemisto::MissionProposalsController` (`accept`, `decline`) en v1, avec
    # leurs gardes : seuls les admins du hub (404 sinon), un hub parmi ceux
    # qu'on administre, un référent membre du hub (validation du modèle).
    #
    # La mission écrite est celle du modèle (`Mission`, `assign_rows`) : rien
    # n'est réécrit ici. Accepter ou décliner une idée écrit à la personne qui
    # l'a proposée (e-mail) : geste de l'écran. Créer et corriger aussi (l'enveloppe
    # d'heures et le référent touchent aux Semos) : (`require_screen!`, 403
    # `screen_only` pour un jeton). Refusés en prise d'identité.
    class MyMissionAdminController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include MyMissionsAccess
      include MissionPhotoUploads

      before_action :refuse_impersonation!, except: %i[new_form edit_form]
      before_action :require_admin!
      before_action :require_screen!, only: %i[create update accept decline]
      before_action :load_mission, only: %i[edit_form update accept decline]

      def new_form
        mission = Mission.new(hub_id: admin_hub_ids.first, places: 1)
        mission.referent = Mission.default_referent_for(mission.hub)
        render json: { mission_form: form_json(mission) }
      end

      def edit_form
        render json: { mission_form: form_json(@mission) }
      end

      def create
        mission = Mission.new(mission_params.merge(hub_id: chosen_hub_id, created_by: member))
        resolved = with_resolved_photos(mission, rows) or return
        mission.assign_rows(**resolved)
        return render_refused(mission) unless mission.save
        remember_default_referent(mission)
        render json: { member_mission: @missions.show(mission.reload), notice: I18n.t("missions.flash.created") }, status: :created
      end

      def update
        @mission.assign_attributes(mission_params)
        resolved = with_resolved_photos(@mission, rows) or return
        @mission.assign_rows(**resolved)
        return render_refused(@mission) unless @mission.save
        remember_default_referent(@mission)
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.flash.updated") }
      end

      # L'idée devient une mission à pourvoir ; l'admin la complète ensuite.
      def accept
        return render_error("not_a_proposal", :unprocessable_content) unless @mission.proposed?
        @mission.update!(status: "open", decision_note: note)
        MissionMailer.proposal_accepted(@mission).deliver_later
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.proposals.accepted") }
      end

      # L'idée est classée, avec un mot pour la personne.
      def decline
        return render_error("not_a_proposal", :unprocessable_content) unless @mission.proposed?
        @mission.update!(status: "archived", decision_note: note)
        MissionMailer.proposal_declined(@mission).deliver_later
        render json: { member_mission: @missions.show(@mission.reload), notice: I18n.t("missions.proposals.declined") }
      end

      private

      def member = @missions.member
      def admin_hub_ids = @missions.admin_hub_ids

      def load_mission
        return if performed?
        @mission = @missions.find(params[:id])
        render_not_found unless @mission && @missions.admin_of?(@mission)
      end

      # Un hub parmi ceux qu'on administre, à défaut le premier (comme la v1).
      def chosen_hub_id
        wanted = source[:hub_id].to_i
        admin_hub_ids.include?(wanted) ? wanted : admin_hub_ids.first
      end

      def note = params[:note].to_s.strip.first(2000).presence

      # Les champs voyagent sous `mission` (le formulaire) ; `description_html`
      # est le texte riche de l'éditeur.
      def source
        @source ||= params[:mission].is_a?(ActionController::Parameters) ? params[:mission] : ActionController::Parameters.new
      end

      def mission_params
        attrs = source.permit(*Mission::EDITABLE_ATTRIBUTES).to_h
        attrs["description"] = source[:description_html] if source.key?(:description_html)
        attrs["referent_id"] = nil if attrs["referent_id"].present? && !Member.exists?(id: attrs["referent_id"])
        attrs
      end

      # Une clé présente remplace la liste entière : ce qui n'est plus envoyé est
      # supprimé (une ligne garde son `id` pour rester). Une photo nouvelle porte
      # `image`, un `signed_id` de /direct_uploads. `achieved` est un booléen.
      def rows
        %i[outcomes indicators photos].each_with_object({}) do |key, out|
          next unless source.key?(key)
          list = source[key]
          list = list.is_a?(Array) ? list : []
          out[key] = list.filter_map do |row|
            next unless row.respond_to?(:to_unsafe_h)
            h = row.to_unsafe_h.stringify_keys
            h["achieved"] = ActiveModel::Type::Boolean.new.cast(h["achieved"]) ? "1" : "0" if key == :outcomes
            h
          end
        end
      end

      def remember_default_referent(mission)
        return unless ActiveModel::Type::Boolean.new.cast(params[:default_referent]) && mission.referent
        Mission.set_default_referent!(mission.hub, mission.referent)
      end

      # Le formulaire : la mission (ou ses valeurs d'avant), les listes à choix,
      # et pour chaque hub administré ses membres (le référent) et son référent
      # par défaut. Les libellés sont ceux de la v1 (`missions.*`).
      def form_json(mission)
        hubs = Hub.where(id: admin_hub_ids).order(:name).to_a
        statuses = mission.proposed? ? Mission::STATUSES : Mission::STATUSES - %w[proposed]
        {
          mission: mission_values(mission),
          hubs: hubs.map { { id: _1.id, name: _1.name } },
          candidates: hubs.flat_map { |hub| MissionEquipe.hub_members([ hub.id ]).map { |m| person(m).merge(hub_id: hub.id) } },
          default_referents: hubs.to_h { |hub| [ hub.id.to_s, person(Mission.default_referent_for(hub)) ] },
          statuses: statuses.map { { key: _1, label: I18n.t("missions.statuses.#{_1}") } },
          categories: Mission::CATEGORIES.map { { key: _1, label: I18n.t("missions.categories.#{_1}") } },
          duration_kinds: Mission::DURATION_KINDS.map { { key: _1, label: I18n.t("missions.form.duration_kinds.#{_1}") } },
          location_kinds: Mission::LOCATION_KINDS.map { { key: _1, label: I18n.t("missions.form.location_kinds.#{_1}") } },
          limits: { max_photos: Mission::MAX_PHOTOS, places: 50 }
        }
      end

      def mission_values(mission)
        {
          id: mission.id, hub_id: mission.hub_id, title: mission.title.to_s,
          description_html: ActionController::Base.helpers.sanitize(mission.description&.body&.to_html.to_s),
          status: mission.status, category: mission.category, duration_kind: mission.duration_kind,
          starts_on: mission.starts_on, ends_on: mission.ends_on, places: mission.places,
          hours_envelope: mission.hours_envelope&.to_f, location_kind: mission.location_kind, location: mission.location.to_s,
          first_step: mission.first_step?, referent_id: mission.referent_id,
          outcomes: mission.outcomes.select(&:persisted?).map { { id: _1.id, title: _1.title, achieved: _1.achieved? } },
          indicators: mission.indicators.select(&:persisted?).map { { id: _1.id, name: _1.name, unit: _1.unit.to_s, target: _1.target&.to_f, value: _1.value.to_f } },
          photos: mission.photos.select { _1.persisted? && _1.image.attached? }.map do |p|
            { id: p.id, caption: p.caption.to_s,
              url: Rails.application.routes.url_helpers.rails_representation_path(p.image.variant(resize_to_fill: [ 160, 160 ]), only_path: true) }
          end
        }
      end
    end
  end
end
