module Api
  module V1
    module Academio
      # Semisto Experience (2026-10-08) — LA RÉPARTITION DATÉE du bénéfice net
      # des sessions : formateur / pot Academy / pot d'un projet. Une
      # répartition se remplace (nouvelle date), elle ne se corrige pas.
      class ExperienceShareRulesController < BaseController
        def index
          rules = Current.hub.experience_share_rules.chronological.includes(:pot_project)
          render json: { experience_share_rules: rules.map { |r| serialize(r) } }
        end

        def create
          rule = Current.hub.experience_share_rules.new(
            effective_from: params.require(:effective_from), trainer_percent: params.require(:trainer_percent),
            pole_percent: params.require(:pole_percent), project_percent: params.require(:project_percent),
            pot_project: params[:pot_project_id].present? ? Current.hub.projects.find(params[:pot_project_id]) : nil,
            created_by: Current.user
          )
          rule.save!
          render json: { experience_share_rule: serialize(rule) }, status: :created
        end

        private

        def serialize(rule)
          { id: rule.id, effective_from: rule.effective_from, trainer_percent: rule.trainer_percent,
            pole_percent: rule.pole_percent, project_percent: rule.project_percent,
            pot_project_id: rule.pot_project_id, pot_project: rule.pot_project&.name, created_at: rule.created_at }
        end
      end
    end
  end
end
