# v2 : les VENTES du comptoir en React (`/app/administration/sales`), telles que
# l'écran v1 `Administratio::SalesController#index` les compose : les ventes de
# l'exercice de la barre (par date de vente), les plus récentes d'abord, le
# total TTC en pied, et les colonnes choisies par la personne (table « sales »).
# Une vente d'un exercice clôturé est figée : sa rangée le dit, et ses
# cellules ne s'ouvrent pas (la v1 fait de même). Lecture pure.
class Administratio::SalesView
  CAP = Administratio::ExpensesView::CAP
  class_attribute :plafond, default: CAP
  TABLE = "sales".freeze
  D = Administratio::ExpensesView

  attr_reader :hub, :user, :structure, :annee

  def initialize(hub:, user:, structure:, annee:)
    @hub, @user, @structure, @annee = hub, user, structure, annee
  end

  def as_json(*)
    rows = filtre.recent.includes(:items, :contact, :revenues).limit(plafond).to_a
    locks = self.class.locks(hub)
    total = filtre.count
    {
      colonnes: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: rows.map { |s| self.class.ligne(s, locks) },
      total: total,
      plafond: plafond,
      truncated: total > plafond,
      totaux: { total: filtre.sum(:total_cents) },
      aucune: !hub.shop_sales.exists?,
      options: { paiements: self.class.paiements }
    }
  end

  private

  def periode = Administratio::HomeView.new(hub: hub, user: user, structure: structure, annee: annee).fiscal_year_period
  def filtre = @filter ||= (p = periode) ? hub.shop_sales.where(sold_at: p) : hub.shop_sales

  public

  def self.paiements = Shop::Sale::PAYMENT_METHODS.map { |p| { cle: p, libelle: I18n.t("administratio.sales.payment_label.#{p}") } }

  # Les exercices clôturés du hub, lus une fois pour toute la liste (la règle
  # de `Shop::Sale#closed_fiscal_year`, sans une requête par rangée).
  # Une vente sans recette retombe sur la structure par défaut du hub.
  Locks = Struct.new(:exercices, :default_structure)

  def self.locks(hub)
    Locks.new(FiscalYear.closed.where(structure_id: hub.structures.select(:id)).includes(:structure).to_a, Structure.default_for(hub)&.id)
  end

  def self.verrou(sale, locks)
    structure_id = sale.revenues.min_by(&:id)&.structure_id || locks.default_structure
    locks.exercices.find { |y| y.structure_id == structure_id && y.range.cover?(sale.sold_at) }
  end

  def self.lock_message(year) = year && I18n.t("activerecord.errors.messages.fiscal_year_closed", label: year.label, structure: year.structure.name)

  # L'acheteur : le contact lié (sa fiche s'ouvre), sinon « Vente comptoir » et
  # le nom libre éventuel.
  def self.purchaser(s)
    if s.contact
      { contact: true, nom: s.contact.display_name.to_s, url: Administratio::ReactLinks.fournisseur(contact_id: s.contact.id) }
    else
      { contact: false, nom: [ I18n.t("administratio.sales.buyer_kind.comptoir"), s.customer_label.presence ].compact.join(" · "), url: nil }
    end
  end

  # La rangée d'UNE vente, telle que l'édition en ligne la rend.
  def self.single_row(sale) = ligne(sale, locks(sale.hub))

  def self.ligne(s, locks)
    lock = verrou(s, locks)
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
      valeurs: { sold_at: s.sold_at&.iso8601, payment_method: s.payment_method.to_s, note: s.note.to_s }
    }
  end

  PATHS = Rails.application.routes.url_helpers
end
