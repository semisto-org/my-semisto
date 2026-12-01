module Api
  module V1
    module Administratio
      # 2026-10-22 — Administratif › Catégories, par l'API (scope `administratio`).
      # Mêmes gestes que l'écran, mêmes écritures du modèle : renommer et
      # supprimer déplacent les pièces (`moved` / `kept` dans la réponse).
      class FinanceCategoriesController < BaseController
        before_action :set_category, only: %i[update destroy move]

        def index
          usage = FinanceCategory.usage_for(current_hub)
          categories = current_hub.finance_categories.ordered.to_a
          connus = categories.map { |c| c.label.downcase }
          render json: {
            finance_categories: categories.map { |c| category_json(c, usage) },
            unlisted: usage.reject { |cle, _| connus.include?(cle) }.values
                           .map { |u| { label: u[:label], expenses_count: u[:expenses], revenues_count: u[:revenues] } }
          }
        end

        def create
          category = current_hub.add_finance_category!(label: params[:label], kind: params[:kind])
          render json: { finance_category: category_json(category) }, status: :created
        end

        def update
          outcome = @category.modify!(params.permit(:label, :kind, :enabled).to_h)
          render json: { finance_category: category_json(@category), moved: outcome.moved, kept: outcome.kept }
        end

        def destroy
          replacement = current_hub.finance_categories.find_by(id: params[:replace_with])
          outcome = @category.remove!(replacement: replacement)
          render json: { result: outcome.result, moved: outcome.moved, kept: outcome.kept }
        end

        def move
          @category.move!(params.require(:direction))
          render json: { finance_category: category_json(@category.reload) }
        end

        def merge
          target = current_hub.finance_categories.find(params.require(:into))
          outcome = FinanceCategory.reassign_pieces!(current_hub, from: params.require(:from).to_s, to: target.label)
          render json: { finance_category: category_json(target), moved: outcome.moved, kept: outcome.kept }
        end

        private

        def set_category
          @category = current_hub.finance_categories.find(params[:id])
        end

        def category_json(category, usage = FinanceCategory.usage_for(current_hub))
          u = usage.fetch(category.label.downcase, { expenses: 0, revenues: 0 })
          { id: category.id, label: category.label, kind: category.kind, enabled: category.enabled,
            position: category.position, system: category.system?,
            expenses_count: u[:expenses], revenues_count: u[:revenues] }
        end
      end
    end
  end
end
