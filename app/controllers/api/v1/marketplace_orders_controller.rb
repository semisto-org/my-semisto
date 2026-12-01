module Api
  module V1
    # 2026-10-29 — MES échanges de la marketplace, en LECTURE par jeton
    # (étape 4) : ceux où le porteur achète ou vend, dans le hub du jeton.
    # Un échange qui n'est pas à lui répond 404, comme à l'écran. Les gestes
    # (accepter, refuser, annuler, « Reçu ») restent dans My Semisto.
    class MarketplaceOrdersController < BaseController
      include MarketplaceApi

      ROLES = %w[buyer seller].freeze

      def index
        scope = mine
        scope = scope.where(status: params[:status]) if MarketplaceOrder::STATUSES.include?(params[:status])
        scope = scope.where(status: MarketplaceOrder::OPEN_STATUSES) if params[:status] == "open"
        case params[:role].presence_in(ROLES)
        when "buyer" then scope = scope.where(buyer: @member)
        when "seller" then scope = scope.where(seller: @member)
        end
        orders = scope.includes(:listing, :buyer, :seller).newest_first.limit(200)
        render json: { marketplace_orders: orders.map { order_json(_1) } }
      end

      def show
        order = mine.find_by(id: params[:id])
        return render_error("not_found", :not_found) unless order
        render json: { marketplace_order: order_json(order) }
      end

      private

      def mine = MarketplaceOrder.where(hub: current_hub).involving(@member)
    end
  end
end
