# Nurserio (P.3) — LA FEATURE : la vue « Préparation ». Picking list CONSOLIDÉE par
# site de retrait × date, agrégée par espèce × contenant sur les commandes en
# préparation ; les commandes « Nouvelles » du périmètre sont signalées à part (« à
# traiter d'abord »). Imprimable (la feuille papier EST l'interface dans les rangs).
class Nurserio::PreparationController < Nurserio::BaseController
  def show
    @sites = sites_scope.ordered
    @site = @sites.find_by(id: params[:site_id]) || @sites.first
    @date = parse_date(params[:on]) || default_date
    return if @site.nil?

    scope = orders_scope.where(pickup_site_id: @site.id, desired_pickup_on: @date)
    @processing_orders = scope.where(status: "processing").includes(order_lines: :stock_batch).order(:order_number)
    @new_orders = scope.where(status: "new").order(:order_number) # à traiter d'abord
    @picking = build_picking_list(@processing_orders)
  end

  private

  # Prochaine date de retrait qui a des commandes à préparer (processing/new) — défaut.
  def default_date
    scope = orders_scope.where(status: %w[processing new]).where.not(desired_pickup_on: nil)
    scope = scope.where(pickup_site_id: @site.id) if @site
    scope.minimum(:desired_pickup_on) || Date.current
  end

  # Agrège les lignes par ESPÈCE × CONTENANT sur toutes les commandes en préparation
  # du périmètre : total consolidé + ventilation par commande. Trié pour la feuille.
  def build_picking_list(orders)
    groups = {}
    orders.each do |order|
      order.order_lines.each do |line|
        species = line.variety_name.presence || line.species_name
        key = [ species, line.container_name ]
        g = groups[key] ||= { species: species, container: line.container_name, total: 0, breakdown: [] }
        g[:total] += line.quantity
        g[:breakdown] << { order: order, quantity: line.quantity }
      end
    end
    groups.values.sort_by { |g| [ g[:species].to_s, g[:container].to_s ] }
  end

  def parse_date(value)
    Date.parse(value) if value.present?
  rescue ArgumentError
    nil
  end
end
