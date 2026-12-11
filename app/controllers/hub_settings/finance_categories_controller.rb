module HubSettings
  # Référentiel des catégories de dépenses/recettes du hub (#387). Même patron que
  # PolesController : liste éditable en place, ajout en bas, activation/désactivation
  # plutôt que suppression (le texte reste posé sur les pièces déjà encodées).
  class FinanceCategoriesController < BaseController
    def index
      # v2 (2026-12) : l'écran « Catégories comptables » des Réglages du hub (`/app/hub/reglages/categories-financieres`)
      # offre ce que cette page offrait, à l'admin du hub, sans la lentille `administratio`. `?ancienne=1` la garde servie.
      return if redirige_ecran_du_hub_vers_react

      @categories = current_hub.finance_categories.ordered
    end

    def create
      current_hub.add_finance_category!(label: category_params[:label], kind: category_params[:kind])
      redirect_to hub_settings_finance_categories_path, notice: t("flash.finance_categories.added")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to hub_settings_finance_categories_path, alert: e.record.errors.full_messages.to_sentence
    end

    def update
      category = current_hub.finance_categories.find(params[:id])
      category.modify!(category_params) # 2026-10-22 — un renommage déplace les pièces
      redirect_to hub_settings_finance_categories_path, notice: t("flash.finance_categories.updated")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to hub_settings_finance_categories_path, alert: e.record.errors.full_messages.to_sentence
    end

    private

    def category_params
      params.require(:finance_category).permit(:label, :kind, :enabled)
    end
  end
end
