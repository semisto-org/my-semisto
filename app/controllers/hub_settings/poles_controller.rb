module HubSettings
  class PolesController < BaseController
    def index
      return redirige_vers_react
      current_hub.ensure_default_poles!
      @poles = current_hub.poles.order(:position)
      @rules_by_pole = current_hub.contribution_rules.includes(:closings).order(effective_from: :desc).group_by(&:pole_id)
    end

    def create
      current_hub.add_pole!(params.require(:pole)[:label])
      redirect_to hub_settings_poles_path, notice: t("flash.poles.added")
    end

    def update
      pole = current_hub.poles.find(params[:id])
      pole.update!(params.require(:pole).permit(:label, :enabled))
      redirect_to hub_settings_poles_path, notice: t("flash.poles.updated")
    end
  end
end
