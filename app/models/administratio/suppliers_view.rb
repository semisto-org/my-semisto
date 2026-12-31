# v2 : le répertoire des FOURNISSEURS d'Administratif en React
# (`/app/administration/suppliers`), tel que l'écran v1
# `Administratio::SuppliersController#index` le compose : une ligne par
# contrepartie (un contact du hub, ou un nom tapé sur des dépenses), les mêmes
# filtres (recherche, rôles, tri par colonne), les totaux du pied sur tout le
# filtre, et les colonnes choisies par la personne (`Administratio::TableColumns`).
# Lecture pure.
#
# La période est l'exercice que l'écran envoie (`HomeView#fiscal_year_period` :
# l'exercice propre de la structure choisie, sinon l'année civile ; aucun filtre
# de date pour « tous les exercices »).
#
# Le calcul est celui de la v1 (`AdministratioSupplier.repertoire`) : quelques
# requêtes pour toute la liste, jamais une par rangée. Au-delà de PLAFOND lignes,
# la liste s'arrête et le dit ; les totaux portent toujours sur tout le filtre.
class Administratio::SuppliersView
  CAP = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :cap, default: CAP
  TABLE = "suppliers".freeze
  PATHS = Rails.application.routes.url_helpers

  attr_reader :hub, :user, :structure, :period, :params

  def initialize(hub:, user:, structure:, period:, params:)
    @hub, @user, @structure, @period, @params = hub, user, structure, period, params
  end

  def as_json(*)
    all = rows
    {
      filters: filters_json,
      columns: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: all.first(cap).map { |l| row(l) },
      total: all.size,
      cap: cap,
      truncated: all.size > cap,
      totals: { expenses: all.sum(&:expenses_excl_vat), revenues: all.sum(&:revenues_excl_vat), to_pay: all.sum(&:to_pay) },
      none: all.empty? && !hub.expenses.exists? && !hub.revenues.where.not(contact_id: nil).exists?
    }
  end

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def request_query = params[:q].to_s.strip.presence
  def roles = Array(params[:roles]).map(&:to_s) & AdministratioSupplier::ROLES
  def sort_order = params[:sort].presence_in(AdministratioSupplier::SORTS.keys)
  def direction = sort_order && params[:direction] == "asc" ? "asc" : "desc"

  private

  def rows
    @rows ||= AdministratioSupplier.directory(hub, structure: structure, period: period, q: request_query, roles: roles, sort_order: sort_order, direction: direction)
  end

  def filters_json
    {
      q: request_query,
      roles: roles,
      sort_order: sort_order,
      direction: (direction if sort_order),
      active: request_query.present? || roles.any?,
      options: {
        roles: AdministratioSupplier::ROLES.map { |r| { key: r, label: I18n.t("administratio.fournisseurs.role.#{r}") } },
        sorts: AdministratioSupplier::SORTS.keys.map { |t| { key: t, label: I18n.t("administratio.fournisseurs.colonnes.#{AdministratioSupplier::SORTED_COLUMNS.fetch(t)}") } }
      }
    }
  end

  # ── Une rangée ───────────────────────────────────────────────────────────

  def row(l)
    c = l.contact
    {
      # La clé de la rangée et du tiroir : le contact, sinon le nom tapé.
      key: c ? "c#{c.id}" : "n:#{l.name}",
      contact_id: c&.id,
      name: l.name,
      role: { key: l.role, label: I18n.t("administratio.fournisseurs.role.#{l.role}") },
      records: l.nb,
      expenses: l.expenses_excl_vat,
      expenses_count: l.expenses_count,
      revenues: l.revenues_excl_vat,
      revenues_count: l.revenues_count,
      to_pay: l.to_pay,
      latest: l.latest&.iso8601,
      member: l.membership_fee && { state: l.membership_fee, until_date: l.membership_fee_until&.iso8601 },
      semos: l.semos_cents,
      vat_number: c&.vat_number.presence,
      email: c&.email.presence,
      city: c&.city.presence,
      page: c && Administratio::ReactLinks.contact(c.id)
    }
  end
end
