module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — les VENTES au comptoir (8.3b), comme
      # l'écran Administratio › Ventes : lister, enregistrer, annuler. Une vente
      # validée génère sa/ses recette(s), décrémente le stock et poste le mouvement
      # de caisse (si espèces) — tout dans le MODÈLE (`Shop::Sale#finalize!`), que
      # l'API déclenche par le même `create!` que l'écran. Lignes : `items_attributes`
      # (`shop_product_id` + `quantity`), le reste est figé depuis le produit.
      #
      # 2026-10-21 — lire et CORRIGER une vente (`update`), comme l'écran : lignes
      # (`id` pour une ligne existante, `product_name`, `unit_price_cents` TTC,
      # `quantity`, `vat_rate`, `_destroy`), date, paiement, acheteur (`contact_id`
      # OU `customer_label`). Les recettes, le stock et la caisse suivent
      # (`Shop::Sale#resync!`) ; exercice clôturé ou recette rapprochée → 422.
      class SalesController < BaseController
        before_action :reject_foreign_products!, only: %i[create update]
        before_action :reject_foreign_contact!, only: %i[create update]

        def index
          sales = current_hub.shop_sales.recent.includes(:items).limit(100).offset([ params[:offset].to_i, 0 ].max)
          render json: { sales: sales.map { |s| serialize(s) } }
        end

        def show
          render json: { sale: serialize(current_hub.shop_sales.find(params[:id])) }
        end

        def create
          sale = current_hub.shop_sales.create!(sale_params)
          render json: { sale: serialize(sale.reload) }, status: :created
        end

        def update
          sale = current_hub.shop_sales.find(params[:id])
          sale.update!(sale_update_params)
          render json: { sale: serialize(sale.reload) }
        end

        def destroy
          sale = current_hub.shop_sales.find(params[:id])
          return head(:no_content) if sale.destroy
          render_error("invalid", :unprocessable_content, messages: sale.errors.full_messages)
        end

        private

        def sale_params
          params.permit(:sold_at, :payment_method, :customer_label, :contact_id, :note,
                        items_attributes: %i[shop_product_id quantity])
        end

        def sale_update_params
          params.permit(:sold_at, :payment_method, :customer_label, :contact_id, :note,
                        items_attributes: %i[id shop_product_id product_name quantity unit_price_cents vat_rate _destroy])
        end

        def reject_foreign_contact!
          id = params[:contact_id].presence
          return if id.nil? || current_hub.contacts.exists?(id: id)

          render_error("invalid", :unprocessable_content, messages: [ "contact_id introuvable dans ce hub" ])
        end

        # Isolation stricte (ISC-204) : une ligne ne vend jamais le produit d'un autre
        # hub (elle en figerait le prix et en décrémenterait le stock).
        def reject_foreign_products!
          items = params[:items_attributes]
          items = items.values if items.is_a?(ActionController::Parameters) # forme indexée {"0" => {…}}
          ids = Array(items).filter_map { |item| item[:shop_product_id].presence&.to_s }.uniq
          return if ids.empty? || current_hub.shop_products.where(id: ids).count == ids.size

          render_error("invalid", :unprocessable_content, messages: [ "shop_product_id introuvable dans ce hub" ])
        end

        def serialize(sale)
          { id: sale.id, sold_at: sale.sold_at, payment_method: sale.payment_method,
            customer_label: sale.customer_label, contact_id: sale.contact_id, note: sale.note, total_cents: sale.total_cents,
            revenue_ids: sale.revenues.ids,
            items: sale.items.map { |i|
              { id: i.id, shop_product_id: i.shop_product_id, product_name: i.product_name, quantity: i.quantity,
                unit_price_cents: i.unit_price_cents, vat_rate: i.vat_rate, total_cents: i.total_cents }
            } }
        end
      end
    end
  end
end
