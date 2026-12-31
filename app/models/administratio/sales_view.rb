# v2 : les VENTES du comptoir en React (`/app/administration/sales`), telles que
# l'écran v1 `Administratio::SalesController#index` les compose : les ventes de
# l'exercice de la barre (par date de vente), les plus récentes d'abord, le
# total TTC en pied, et les colonnes choisies par la personne (table « sales »).
# Une vente d'un exercice clôturé est figée : sa rangée le dit, et ses
# cellules ne s'ouvrent pas (la v1 fait de même). Lecture pure.
class Administratio::SalesView
  CAP = Administratio::ExpensesView::CAP
  class_attribute :cap, default: CAP
  TABLE = "sales".freeze
  D = Administratio::ExpensesView

  attr_reader :hub, :user, :structure, :year

  def initialize(hub:, user:, structure:, year:)
    @hub, @user, @structure, @year = hub, user, structure, year
  end

  def as_json(*)
    rows = filter.recent.includes(:items, :contact, :revenues).limit(cap).to_a
    locks = self.class.locks(hub)
    total = filter.count
    {
      columns: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: rows.map { |s| self.class.row(s, locks) },
      total: total,
      cap: cap,
      truncated: total > cap,
      totals: { total: filter.sum(:total_cents) },
      none: !hub.shop_sales.exists?,
      options: { payments: self.class.payments }
    }
  end

  private

  def period = Administratio::HomeView.new(hub: hub, user: user, structure: structure, year: year).fiscal_year_period
  def filter = @filter ||= (p = period) ? hub.shop_sales.where(sold_at: p) : hub.shop_sales

  public

  def self.payments = Shop::Sale::PAYMENT_METHODS.map { |p| { key: p, label: I18n.t("administratio.sales.payment_label.#{p}") } }

  # Les exercices clôturés du hub, lus une fois pour toute la liste (la règle
  # de `Shop::Sale#closed_fiscal_year`, sans une requête par rangée).
  # Une vente sans recette retombe sur la structure par défaut du hub.
  Locks = Struct.new(:fiscal_years, :default_structure)

  def self.locks(hub)
    Locks.new(FiscalYear.closed.where(structure_id: hub.structures.select(:id)).includes(:structure).to_a, Structure.default_for(hub)&.id)
  end

  def self.lock(sale, locks)
    structure_id = sale.revenues.min_by(&:id)&.structure_id || locks.default_structure
    locks.fiscal_years.find { |y| y.structure_id == structure_id && y.range.cover?(sale.sold_at) }
  end

  def self.lock_message(year) = year && I18n.t("activerecord.errors.messages.fiscal_year_closed", label: year.label, structure: year.structure.name)

  # L'acheteur : le contact lié (sa fiche s'ouvre), sinon « Vente comptoir » et
  # le nom libre éventuel.
  def self.purchaser(s)
    if s.contact
      { contact: true, name: s.contact.display_name.to_s, url: Administratio::ReactLinks.supplier(contact_id: s.contact.id) }
    else
      { contact: false, name: [ I18n.t("administratio.sales.buyer_kind.comptoir"), s.customer_label.presence ].compact.join(" · "), url: nil }
    end
  end

  # La rangée d'UNE vente, telle que l'édition en ligne la rend.
  def self.single_row(sale) = row(sale, locks(sale.hub))

  def self.row(s, locks)
    lock = lock(s, locks)
    {
      id: s.id,
      date: s.sold_at&.iso8601,
      articles: s.summary,
      buyer: purchaser(s),
      payment_method: I18n.t("administratio.sales.payment_label.#{s.payment_method}", default: s.payment_method.to_s),
      note: s.note.presence,
      total: s.total_cents.to_i,
      # Exercice clôturé : la vente ne se corrige plus (ni en ligne, ni dans le tiroir).
      frozen: lock_message(lock),
      # Une note sur plusieurs lignes se corrige dans le tiroir (v1 `note_fiche`).
      note_multiligne: s.note.to_s.include?("\n"),
      field_values: { sold_at: s.sold_at&.iso8601, payment_method: s.payment_method.to_s, note: s.note.to_s }
    }
  end

  PATHS = Rails.application.routes.url_helpers
end
