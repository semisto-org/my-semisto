module Api
  module V1
    module Nurserio
      # ISC-439 — les commandes de pépinière : la boucle se ferme enfin par
      # l'API. Chaque transition APPELLE la méthode du modèle (process!/ready!/
      # pick_up!/cancel!) : la légalité des états, la réservation de stock et sa
      # libération vivent LÀ, jamais ici. La réservation partielle d'un
      # `process` est rendue NON SILENCIEUSE : les lignes non servables sortent
      # dans la réponse, comme à l'écran.
      class OrdersController < BaseController
        def index
          orders = Nursery::Order.where(hub: Current.hub).recent
            .with_status(params[:status])
            .offset(params[:offset].to_i).limit(100)
          render json: { orders: orders.map { |o| serialize(o) } }
        end

        def show
          render json: { order: serialize(find_order, lines: true) }
        end

        def create
          order = Nursery::Order.new(
            hub: Current.hub,
            member_id: params[:member_id],
            customer_name: params[:customer_name],
            customer_email: params[:customer_email].to_s,
            customer_phone: params[:customer_phone].to_s,
            pickup_site_id: params[:pickup_site_id],
            desired_pickup_on: params[:desired_pickup_on],
            notes: params[:notes].to_s,
            price_level: params[:price_level].presence || "standard",
            is_member: params[:member_id].present?
          )
          Array(params[:lines]).each do |line|
            order.order_lines.build(stock_batch_id: line[:stock_batch_id], quantity: line[:quantity])
          end
          return render_error("lines_required", :unprocessable_content) if order.order_lines.empty?
          order.save!
          order.recalculate!
          render json: { order: serialize(order.reload, lines: true) }, status: :created
        end

        def process_order
          result = find_order.process!
          render json: {
            order: serialize(result.order.reload, lines: true),
            fully_reserved: result.fully_reserved?,
            unservable_lines: result.unservable_lines.map { |l| { id: l.id, species: l.species_name, quantity: l.quantity } }
          }
        end

        def ready
          order = find_order
          order.ready!
          render json: { order: serialize(order.reload) }
        end

        def pickup
          order = find_order
          order.pick_up!
          render json: { order: serialize(order.reload) }
        end

        def cancel
          order = find_order
          order.cancel!
          render json: { order: serialize(order.reload) }
        end

        private

        def find_order = Nursery::Order.where(hub: Current.hub).find(params[:id])

        def serialize(order, lines: false)
          data = {
            id: order.id, order_number: order.order_number, status: order.status,
            customer_name: order.customer_name, member_id: order.member_id,
            pickup_site: order.pickup_site&.name, desired_pickup_on: order.desired_pickup_on,
            total_cents: order.total_cents, price_level: order.price_level,
            created_at: order.created_at
          }
          if lines
            data[:lines] = order.order_lines.map { |l|
              { id: l.id, species: l.species_name, variety: l.variety_name, container: l.container_name,
                quantity: l.quantity, reserved_quantity: l.reserved_quantity,
                unit_price_cents: l.unit_price_cents, total_cents: l.total_cents, stock_batch_id: l.stock_batch_id }
            }
          end
          data
        end
      end
    end
  end
end
