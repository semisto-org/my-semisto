module Academio
  # Semisto Experience (2026-10-08) — LA RÉPARTITION du bénéfice net des
  # sessions : formateur / pot Academy / pot d'un projet, datée. Une
  # répartition ne se corrige pas : on en publie une nouvelle à une date.
  class ExperienceShareRulesController < InterfaceController
    self.interface_key = "academio"

    def index
      redirige_vers_react # la répartition est en React (`/app/academy/experience/repartition`)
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
  end
end
