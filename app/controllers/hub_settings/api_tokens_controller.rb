module HubSettings
  # ISC-371 — vue d'ADMINISTRATION des jetons du hub : voir qui en détient, et
  # pouvoir les révoquer. L'ÉMISSION a quitté cette page pour « Compte & réglages »
  # (`AccountController#api_tokens`) : elle vivait sous `require_admin`, ce qui
  # rendait l'API inatteignable à tout membre non-admin — un jeton n'accorde
  # pourtant que les droits qu'on a déjà (ISC-372).
  class ApiTokensController < BaseController
    def index
      return redirige_vers_react
      @tokens = ApiToken.where(hub: current_hub).includes(:user).order(created_at: :desc)
    end

    def revoke
      ApiToken.where(hub: current_hub).find(params[:id]).revoke!
      redirect_to hub_settings_api_tokens_path, notice: t("flash.api_tokens.revoked")
    end
  end
end
