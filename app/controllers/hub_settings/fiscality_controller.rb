# ISC-222 (volet TVA) — configuration fiscale du hub : les taux de TVA proposés
# dans les finances (Administratio) s'éditent ici, par les admins du hub. Plus
# aucun taux pays en dur dans les modèles (Expense/Revenue lisent le hub).
module HubSettings
  class FiscalityController < BaseController
    def show
      redirige_vers_react
    end

    def update
      if current_hub.update(fiscality_params)
        redirect_to hub_settings_fiscality_path, notice: t("flash.hub_settings_fiscality.updated")
      else
        flash.now[:alert] = current_hub.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    private

    # #372 — le tarif kilométrique du hub (remboursements de frais) se règle ici :
    # c'est un paramètre fiscal indexé, au même titre que les taux de TVA.
    def fiscality_params = params.require(:hub).permit(:vat_rates_text, :mileage_rate_euros)
  end
end
