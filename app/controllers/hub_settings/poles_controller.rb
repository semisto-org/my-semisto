module HubSettings
  class PolesController < BaseController
    def index
      redirige_vers_react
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
