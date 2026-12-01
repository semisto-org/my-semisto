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
          locaux = current_hub.nova_skills.includes(:meeting_type).order(:kind, :title)
          globaux = NovaSkill.where(hub_id: nil).savoirs.order(:title)
          render json: { nova_skills: locaux.map { |s| skill_json(s) } + globaux.map { |s| skill_json(s) } }
        end

        def create
          skill = current_hub.nova_skills.create!(skill_params)
          render json: { nova_skill: skill_json(skill) }, status: :created
        end

        def update
          @skill.update!(skill_params)
          render json: { nova_skill: skill_json(@skill) }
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
          @skill.valider!
          render json: { nova_skill: skill_json(@skill) }
        end

        private

        def set_skill = @skill = current_hub.nova_skills.find(params[:id])

        # `meeting_type_id` vide → nil : c'est le gabarit PAR DÉFAUT du hub.
        def skill_params
          attrs(:nova_skill, :title, :usage, :kind, :meeting_type_id, :enabled, :body)
            .tap { |p| p[:meeting_type_id] = p[:meeting_type_id].presence if p.key?(:meeting_type_id) }
        end

        def skill_json(skill)
          { id: skill.id, title: skill.title, usage: skill.usage, kind: skill.kind,
            meeting_type_id: skill.meeting_type_id, enabled: skill.enabled,
            global: skill.hub_id.nil?, pending: skill.pending, proposed_by_id: skill.proposed_by_id,
            body: skill.corps }
        end
      end
    end
  end
end
