module Api
  module V1
    module HubSettings
      # #387 — le référentiel des catégories de dépenses/recettes du hub, par
      # l'API. Même patron que l'écran : ajout en bas (`Hub#add_finance_category!`),
      # activation/désactivation plutôt que suppression — le libellé reste posé
      # sur les pièces déjà encodées.
      class FinanceCategoriesController < BaseController
        def index
          render json: { finance_categories: current_hub.finance_categories.ordered.map { |c| category_json(c) } }
        end

        def create
          category = current_hub.add_finance_category!(label: category_params[:label], kind: category_params[:kind])
          render json: { finance_category: category_json(category) }, status: :created
        end

        def update
          category = current_hub.finance_categories.find(params[:id])
          category.modify!(category_params) # 2026-10-22 — un renommage déplace les pièces
          render json: { finance_category: category_json(category) }
        end

        private

        def category_params = attrs(:finance_category, :label, :kind, :enabled)

        def category_json(category)
          { id: category.id, label: category.label, kind: category.kind,
            enabled: category.enabled, position: category.position }
        end
      end
    end
  end
end
