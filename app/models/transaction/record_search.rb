# Rapprochement « parfait » (2026-10-20) — « Chercher une autre pièce » : quand la
# bonne pièce n'a pas le montant exact (paiement partiel, frais déduits, arrondi),
# on la cherche par son nom, son fournisseur ou son client, sa référence, ou un
# montant. Seulement les pièces du bon sens (dépense pour un débit, recette pour un
# crédit), du hub, pas encore rattachées à un mouvement. Les pièces à régler d'abord,
# puis les plus proches en date du mouvement.
class Transaction::RecordSearch
  LIMIT = 20

  Outcome = Data.define(:kind, :record, :titre, :date, :ecart_jours, :tiers, :statut, :montant_cents, :ecart_cents) do
    def document_type = kind == :expense ? "Expense" : "Revenue"
    def solde? = record.is_a?(Expense) ? record.paid? : record.received?
  end

  def initialize(hub, transaction, search)
    @hub = hub
    @tx = transaction
    @search_query = search.to_s.strip
  end

  def resultats
    return [] if @search_query.blank?

    records = @tx.debit? ? depenses : recettes
    records.map { resultat(_1) }
          .sort_by { [ _1.solde? ? 1 : 0, _1.ecart_jours || 99_999 ] }
          .first(LIMIT)
  end

  private

  def motif = "%#{ActiveRecord::Base.sanitize_sql_like(@search_query)}%"

  # « 742,50 », « 742.50 », « 742 » → des centimes ; nil si ce n'est pas un montant.
  def montant_cents
    text = @search_query.delete(" €").tr(",", ".")
    return nil unless text.match?(/\A\d+(\.\d{1,2})?\z/)
    (BigDecimal(text) * 100).to_i
  end

  def ouvertes(klass)
    taken = Transaction.where(reconciled_document_type: klass.name).where.not(reconciled_document_id: nil)
                       .select(:reconciled_document_id)
    klass.where(hub_id: @hub.id, cash_transaction_id: nil).where.not(id: taken)
  end

  def depenses
    scope = ouvertes(Expense).left_joins(:supplier_contact)
    condition = scope.where("expenses.name ILIKE :q OR expenses.supplier ILIKE :q OR expenses.external_ref ILIKE :q " \
                            "OR contacts.organisation_name ILIKE :q OR contacts.last_name ILIKE :q OR contacts.first_name ILIKE :q", q: motif)
    condition = condition.or(scope.where(total_incl_vat_cents: montant_cents)) if montant_cents
    condition.preload(:supplier_contact).order(invoice_date: :desc).limit(200)
  end

  def recettes
    scope = ouvertes(Revenue).left_joins(:contact)
    condition = scope.where("revenues.name ILIKE :q OR revenues.external_ref ILIKE :q " \
                            "OR contacts.organisation_name ILIKE :q OR contacts.last_name ILIKE :q OR contacts.first_name ILIKE :q", q: motif)
    condition = condition.or(scope.where(total_incl_vat_cents: montant_cents)) if montant_cents
    condition.preload(:contact).order(date: :desc).limit(200)
  end

  def resultat(record)
    expense = record.is_a?(Expense)
    date = expense ? (record.invoice_date || record.created_at.to_date) : (record.date || record.created_at.to_date)
    third_party = expense ? (record.supplier_contact&.display_name.presence || record.supplier.presence) : record.contact&.display_name.presence
    kind = expense ? :expense : :revenue
    Outcome.new(kind:, record: record, titre: record.name.presence || "–", date:, ecart_jours: (@tx.date - date).to_i.abs,
                 tiers: third_party, statut: I18n.t("administratio.reconciliation.statut.#{kind}.#{record.status}", default: record.status),
                 montant_cents: record.total_incl_vat_cents, ecart_cents: record.total_incl_vat_cents - @tx.amount_cents.abs)
  end
end
