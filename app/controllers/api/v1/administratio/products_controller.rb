module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — les PRODUITS du comptoir (8.3b), comme
      # l'écran Administratio › Produits : lister, créer, modifier, supprimer.
      # Hub-scopé via `current_hub.shop_products`. Prix TTC en CENTS (`price_cents`)
      # ou en euros (`price_euros`, comme le formulaire) ; la TVA doit être un taux
      # configuré du hub (validé par le modèle). Un produit déjà vendu ne se
      # supprime pas (clé étrangère) : 422 `blocked`, comme l'alerte de l'écran.
      class ProductsController < BaseController
        before_action :set_product, only: %i[update destroy]

        def index
          render json: { products: current_hub.shop_products.ordered.map { |p| serialize(p) } }
        end

        def create
          product = current_hub.shop_products.create!(product_params)
          render json: { product: serialize(product) }, status: :created
        end

        def update
          @product.update!(product_params)
          render json: { product: serialize(@product) }
        end

        def destroy
          @product.destroy!
          head :no_content
        rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
          render_error("blocked", :unprocessable_content)
        end

        private

        def set_product
          @product = current_hub.shop_products.find(params[:id])
        end

        def product_params
          params.permit(:name, :sku, :description, :price_cents, :price_euros, :vat_rate,
                        :stock_quantity, :stock_kind, :active)
        end

        def serialize(product)
          { id: product.id, name: product.name, sku: product.sku, description: product.description,
            price_cents: product.price_cents, vat_rate: product.vat_rate, stock_quantity: product.stock_quantity,
            stock_kind: product.stock_kind, active: product.active }
        end
      end
    end
  end
end
