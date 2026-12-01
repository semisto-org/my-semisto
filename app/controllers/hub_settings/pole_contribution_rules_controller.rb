module HubSettings
  # LA RÈGLE DE CONTRIBUTION D'UN PÔLE AU POT COMMUN (2026-10-07), dans
  # Réglages › Pôles. Admins du hub. Une règle ne se corrige pas : on en pose
  # une nouvelle, à une nouvelle date ; on ne retire que celle qu'aucun bilan
  # clôturé n'a servie (l'historique de ce qui a été versé ne se réécrit pas).
  class PoleContributionRulesController < BaseController
    def create
      pole = current_hub.poles.find(params[:pole_id])
      rule = current_hub.contribution_rules.new(rule_params.merge(pole: pole, created_by: Current.user))
      if rule.save
        redirect_to hub_settings_poles_path, notice: t("flash.contribution_rules.created")
      else
        redirect_to hub_settings_poles_path, alert: rule.errors.full_messages.to_sentence
      end
    end

    def destroy
      rule = current_hub.contribution_rules.where(pole_id: params[:pole_id]).find(params[:id])
      if rule.destroy
        redirect_to hub_settings_poles_path, notice: t("flash.contribution_rules.destroyed")
      else
        redirect_to hub_settings_poles_path, alert: t("flash.contribution_rules.in_use")
      end
    end

    private

    def rule_params = params.require(:contribution_rule).permit(:rate_percent, :effective_from)
  end
end
