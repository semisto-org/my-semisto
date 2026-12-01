# Nurserio (P.3) — base de l'app INTERNE de la pépinière. Grant-gated (`nurserio`)
# et hub-scopée via `current_hub` : toute lecture/écriture passe par des scopes
# rattachés au hub courant, donc aucune fuite inter-hubs (invariant multi-hubs).
class Nurserio::BaseController < InterfaceController
  self.interface_key = "nurserio"

  PER_PAGE = 25

  private

  # ── Scopes hub-scopés (pas d'association Hub → on scope explicitement) ────────
  def orders_scope     = Nursery::Order.where(hub: current_hub)
  def sites_scope      = Nursery::Site.where(hub: current_hub)
  def containers_scope = Nursery::Container.where(hub: current_hub)
  def batches_scope    = Nursery::StockBatch.kept.where(site_id: sites_scope.select(:id))

  # Pagination simple (offset/limit, patron Administratio).
  def paginate(scope)
    @total_count = scope.count
    @pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
    @page  = params[:page].to_i.clamp(1, @pages)
    scope.limit(PER_PAGE).offset((@page - 1) * PER_PAGE)
  end
end
