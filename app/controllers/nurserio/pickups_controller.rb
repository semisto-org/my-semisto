# Nurserio (P.3) — MODE « jour de retrait », pensé TÉLÉPHONE. Les commandes prêtes du
# jour (et en retard, signalées) pour un site : grandes cartes, un tap « Retirée »
# (cible ≥ 44 px, confirmation Turbo immédiate via Nurserio::Orders#pick_up).
class Nurserio::PickupsController < Nurserio::BaseController
  def index
    @sites = sites_scope.pickup_points.ordered
    @sites = sites_scope.ordered if @sites.empty?
    @site = @sites.find_by(id: params[:site_id]) || @sites.first
    @date = parse_date(params[:on]) || Date.current
    return if @site.nil?

    @orders = orders_scope
                .where(pickup_site_id: @site.id, status: "ready")
                .where("desired_pickup_on <= ? OR desired_pickup_on IS NULL", @date)
                .order(Arel.sql("desired_pickup_on ASC NULLS LAST"))
                .includes(:order_lines)
  end

  private

  def parse_date(value)
    Date.parse(value) if value.present?
  rescue ArgumentError
    nil
  end
end
