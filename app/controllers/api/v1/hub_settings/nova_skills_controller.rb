module Api
  module V1
    module HubSettings
      # ISC-618/835 — les SAVOIRS de Nova et ses GABARITS DE COMPTE RENDU, par
      # l'API — le miroir de `::HubSettings::NovaSkillsController`, aux mêmes
      # gardes : admins du hub, portée `current_hub.nova_skills` en lecture comme
      # en écriture. Les savoirs GLOBAUX (hub nul) se LISENT (`global: true`)
      # mais ne s'écrivent pas : ils ne sont pas à ce hub, et `find` ne les
      # trouve pas (404).
      #
      # Le modèle tient les règles : corps borné, gabarit cohérent avec son type
      # de réunion (et un type de CE hub) — un refus est un 422 `invalid`.
      # `toggle` bascule l'état (« l'inverse d'aujourd'hui ») ; rien à forger.
      class NovaSkillsController < BaseController
        before_action :set_skill, only: %i[update destroy toggle approve]

        def index
          local = current_hub.nova_skills.includes(:meeting_type).order(:kind, :title)
          global = NovaSkill.where(hub_id: nil).knowledge.order(:title)
          render json: { nova_skills: local.map { |s| skill_json(s) } + global.map { |s| skill_json(s) } }
        end

        def create
          skill = current_hub.nova_skills.create!(skill_params)
          render json: { nova_skill: skill_json(skill) }, status: :created
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def update
          require_readable_body!("body_not_editable", "body", sent_body?, @skill.body)
          @skill.update!(skill_params(existing: RichBodyWithAttachments.sgids_of(@skill.body)))
          render json: { nova_skill: skill_json(@skill) }
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def destroy
          @skill.destroy!
          head :no_content
        end

        def toggle
          @skill.update!(enabled: !@skill.enabled)
          render json: { nova_skill: skill_json(@skill) }
        end

        # Mémoire d'équipe — valider un savoir proposé par Nova.
        def approve
          @skill.mark_valid!
          render json: { nova_skill: skill_json(@skill) }
        end

        private

        def set_skill = @skill = current_hub.nova_skills.find(params[:id])

        # `meeting_type_id` vide → nil : c'est le gabarit PAR DÉFAUT du hub.
        def skill_params(existing: [])
          attrs(:nova_skill, :title, :usage, :kind, :meeting_type_id, :enabled, :body)
            .tap { |p| p[:meeting_type_id] = p[:meeting_type_id].presence if p.key?(:meeting_type_id) }
            # Le corps garde ses fichiers joints : gardés, neufs (envoi direct) ou retirés.
            .tap { |p| p[:body] = RichBodyWithAttachments.resolve(p[:body].to_s, user: Current.user, hub: current_hub, existing: existing) if p[:body].present? }
        end

        def sent_body? = params.key?(:body) || (params[:nova_skill].respond_to?(:key?) && params[:nova_skill].key?(:body))

        def skill_json(skill)
          { id: skill.id, title: skill.title, usage: skill.usage, kind: skill.kind,
            meeting_type_id: skill.meeting_type_id, enabled: skill.enabled,
            global: skill.hub_id.nil?, pending: skill.pending, proposed_by_id: skill.proposed_by_id,
            body: skill.plain_body }
        end
      end
    end
  end
end
