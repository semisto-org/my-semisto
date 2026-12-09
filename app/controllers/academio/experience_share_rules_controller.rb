module Academio
  # Semisto Experience (2026-10-08) — LA RÉPARTITION du bénéfice net des
  # sessions : formateur / pot Academy / pot d'un projet, datée. Une
  # répartition ne se corrige pas : on en publie une nouvelle à une date.
  class ExperienceShareRulesController < InterfaceController
    self.interface_key = "academio"

    def index
      return redirige_vers_react # la répartition est en React (`/app/academy/experience/repartition`)

      @rules = current_hub.experience_share_rules.chronological.includes(:pot_project, :created_by)
      @current = ExperienceShareRule.in_force_on(current_hub, Date.current)
      @rule = current_hub.experience_share_rules.new(effective_from: Date.current, trainer_percent: 70, pole_percent: 20,
                                                     project_percent: 10, pot_project: @current&.pot_project)
      @projects = pot_projects
    end

    def create
      attrs = params.require(:experience_share_rule).permit(:effective_from, :trainer_percent, :pole_percent, :project_percent)
      rule = current_hub.experience_share_rules.new(attrs.merge(created_by: Current.user))
      rule.pot_project = current_hub.projects.find_by(id: params.dig(:experience_share_rule, :pot_project_id))
      if rule.save
        redirect_to academio_experience_share_rules_path, notice: t("flash.experience_share_rules.created", label: rule.label)
      else
        redirect_to academio_experience_share_rules_path, alert: rule.errors.full_messages.to_sentence
      end
    end

    private

    def pot_projects = current_hub.projects.where(status: "active").where.not(kind: "academy").order(:name)
  end
end
