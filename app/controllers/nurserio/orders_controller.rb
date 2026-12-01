# Nurserio (P.3) — LA FILE de commandes + le détail. Tri par DATE DE RETRAIT (pas
# de création), défaut = « Nouvelles » (là où le stock se réserve). Les actions sont
# les transitions du domaine P.1 (les guards du modèle font foi) ; la réservation
# partielle est signalée, jamais silencieuse (ProcessResult → bandeau au détail).
class Nurserio::OrdersController < Nurserio::BaseController
  before_action :set_order, only: %i[show process_order ready pick_up cancel]

  def index
    @status = params.fetch(:status, "new")
    @site_id = params[:site_id].presence
    @q = params[:q].to_s.strip

    base = filtered_scope
    @counts = base.group(:status).count
    @counts_all = @counts.values.sum

    scope = base
    scope = scope.where(status: @status) unless @status == "all"
    scope = scope.order(Arel.sql("desired_pickup_on ASC NULLS LAST, created_at ASC"))
    @orders = paginate(scope.includes(:pickup_site, :order_lines))
    @sites = sites_scope.ordered
  end

  def show
    @lines_by_site = @order.order_lines.includes(:stock_batch).group_by(&:site_name)
    @unservable = @order.processing? ? under_served_lines(@order) : []
  end

  # new → processing (réserve le stock ; remonte les lignes non servables).
  def process_order
    result = @order.process!
    if result.fully_reserved?
      redirect_to nurserio_order_path(@order), notice: t("nurserio.flash.processed")
    else
      redirect_to nurserio_order_path(@order),
                  alert: t("nurserio.flash.processed_partial", count: result.unservable_lines.size)
    end
  rescue ActiveRecord::RecordInvalid => e
    redirect_to nurserio_order_path(@order), alert: e.record.errors.full_messages.to_sentence
  end

  def ready
    @order.ready!
    redirect_to nurserio_order_path(@order), notice: t("nurserio.flash.readied")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to nurserio_order_path(@order), alert: e.record.errors.full_messages.to_sentence
  end

  # ready → picked_up. Depuis le jour de retrait, on retourne à la liste des retraits.
  def pick_up
    @order.pick_up!
    redirect_after(t("nurserio.flash.picked_up"))
  rescue ActiveRecord::RecordInvalid => e
    redirect_to nurserio_order_path(@order), alert: e.record.errors.full_messages.to_sentence
  end

  def cancel
    @order.cancel!
    redirect_to nurserio_order_path(@order), notice: t("nurserio.flash.cancelled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to nurserio_order_path(@order), alert: e.record.errors.full_messages.to_sentence
  end

  private

  def set_order
    @order = orders_scope.find(params[:id])
  end

  # File filtrée par site de retrait, plage de dates de retrait, et recherche n°/nom.
  def filtered_scope
    scope = orders_scope
    scope = scope.where(pickup_site_id: @site_id) if @site_id
    scope = scope.where("desired_pickup_on >= ?", params[:from]) if params[:from].present?
    scope = scope.where("desired_pickup_on <= ?", params[:to]) if params[:to].present?
    if @q.present?
      scope = scope.where("order_number ILIKE :q OR customer_name ILIKE :q", q: "%#{@q}%")
    end
    scope
  end

  # Lignes sous-servies d'une commande EN PRÉPARATION : réservé < demandé. C'est la
  # réservation partielle rendue visible (espèce, format, demandé vs disponible).
  def under_served_lines(order)
    order.order_lines.includes(:stock_batch).select { |l| l.reserved_quantity < l.quantity }
  end

  # Retour au bon écran après un retrait (détail par défaut ; jour de retrait si demandé).
  def redirect_after(message)
    if params[:return_to] == "retraits"
      redirect_to nurserio_pickups_path(site_id: params[:site_id], on: params[:on]), notice: message
    else
      redirect_to nurserio_order_path(@order), notice: message
    end
  end
end
