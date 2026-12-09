# ISC-1536 / ISC-1545 — les deux réglages de la lentille Finances, par les
# admins du hub : le seuil de sécurité (en mois de charges) et le taux horaire
# de référence du Design Lab (vide tant que l'équipe ne l'a pas fixé).
module HubSettings
  class FinancesController < BaseController
    def show
      redirige_vers_react
    end

    def update
      Financio::Settings.update!(current_hub,
        "safety_months" => params.dig(:financio, :safety_months),
        "reference_hourly_rate_cents" =>
          Financio::Settings.rate_cents_from_euros(params.dig(:financio, :reference_hourly_rate_euros)))
      redirect_to hub_settings_finances_path, notice: t("financio.settings.updated")
    rescue Financio::Settings::Invalid => e
      redirect_to hub_settings_finances_path, alert: e.message
    end
  end
end
