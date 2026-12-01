module Trainings
  # LE CALCUL DU PRIX d'une session Academy (2026-11-04, Michael et Mohammad) —
  # la section « Calcul du prix » des Réglages de la formation. Même garde que
  # les Réglages : l'appartenance au projet (`accessible_projects`), sans grant.
  #
  #   update  → enregistre les coûts, le remplissage visé et la marge ;
  #             avec `apply`, enregistre PUIS applique le prix au tarif de base ;
  #   apply   → applique le prix du calcul tel qu'il est ;
  #   destroy → oublie le calcul de la session : il repart du modèle du type.
  class PriceEstimatesController < ApplicationController
    before_action :require_hub
    before_action :set_activity

    def update
      @activity.save_price_estimate!(estimate_params)
      return apply if params[:apply].present?

      redirect_to back_path, notice: t("price_estimate.flash.saved")
    end

    def apply
      estimate = @activity.apply_price_estimate!(creator: Current.user)
      if estimate
        redirect_to back_path, notice: t("price_estimate.flash.applied", price: helpers.number_to_currency(estimate.selected_price_incl_vat_cents / 100.0))
      else
        redirect_to back_path, alert: t("price_estimate.flash.incomplete")
      end
    end

    def destroy
      @activity.update!(price_estimate: {})
      redirect_to back_path, notice: t("price_estimate.flash.reset")
    end

    private

    def set_activity
      @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
    end

    def back_path = edit_project_training_path(@activity, anchor: "price-calculator")

    def estimate_params
      params.require(:price_estimate).permit(:participants, :margin_percent, :practiced_price_euros, lines: %i[kind label per quantity unit_euros])
    end
  end
end
