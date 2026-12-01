module MySemisto
  # P.2 — « Mes commandes » : l'écran que le legacy anonyme ne pouvait PAS offrir
  # (§2.1). Member-scopé cross-hub, SELF-ONLY : une commande d'un autre membre
  # renvoie 404 (jamais 403 — le portail est opaque).
  #   index → historique (n°, date, statut FR, total, retrait).
  #   show  → détail + phrase de statut chaleureuse + réservation partielle visible.
  class NurseryOrdersController < BaseController
    before_action :require_asbl_member!
    def index
      @orders = member_orders.recent.includes(:pickup_site).to_a
    end

    def show
      @order = member_orders.includes(:pickup_site, order_lines: :stock_batch).find_by(id: params[:id])
      raise ActiveRecord::RecordNotFound if @order.nil?
    end

    private

    # SELF-ONLY : uniquement les commandes liées à CE membre (jamais l'import
    # legacy anonyme, jamais un autre membre).
    def member_orders
      Nursery::Order.where(member_id: current_member.id)
    end
  end
end
