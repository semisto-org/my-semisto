# v2 : la fiche d'une DÉPENSE, ouverte dans le tiroir de la liste React
# (v1 `administratio/expenses/_detail`) : le numéro, le statut, le fournisseur,
# les montants, les lignes multi-taux, les dates, la catégorie, les pôles, la
# structure, la ventilation, les justificatifs et les mouvements bancaires qui
# la soldent, et le journal de la pièce (v1 `administratio/_record_journal`).
# `deletion` dit si la pièce se supprime et à quelle condition (motif exigé
# pour une pièce numérotée, refus si elle est rapprochée ou dans un exercice
# clôturé), comme la fiche v1.
class Administratio::ExpenseRecord
  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  def initialize(expense)
    @e = expense
  end

  def as_json(*)
    e = @e
    who = e.supplier.presence || e.supplier_contact&.display_name
    transactions = e.reconciled_transactions.includes(:cash_account).order(:date, :id).to_a
    reconciled = transactions.sum { |tx| tx.amount_cents.abs }
    {
      id: e.id,
      number: e.numbered? ? e.piece_reference : nil,
      status: { key: e.status, label: H.expense_status_badge(e.status).last },
      supplier: who && {
        name: who,
        url: Administratio::ReactLinks.supplier(contact_id: e.supplier_contact&.id, name: who)
      },
      species: e.cash?,
      label: e.name.presence,
      ttc_cents: e.total_incl_vat_cents.to_i,
      ht_cents: e.amount_excl_vat_cents.to_i,
      vat_cents: e.vat_cents.to_i,
      rate: H.vat_rate_cell(e),
      rows: e.multi_rate? ? e.lines.map { |l| { label: l.label.presence, rate: H.vat_rate_label(l.vat_rate), ht_cents: l.amount_excl_vat_cents.to_i } } : [],
      invoice_date: e.invoice_date&.iso8601,
      payment_date: e.payment_date&.iso8601,
      category: e.category.presence,
      poles: e.poles.sort_by(&:position).map { |p| { id: p.id, name: p.label, color: H.pole_color_of(p) } },
      structure: e.structure && e.hub.structures.many? ? e.structure.name : nil,
      allocation: e.allocations.includes(:project).map { |a| { project: a.project&.name, amount_cents: a.amount_cents.to_i } },
      receipts: e.documents.attachments.map do |a|
        { id: a.id, name: a.filename.to_s, type: a.content_type.to_s, url: PATHS.rails_blob_path(a, disposition: "inline", only_path: true) }
      end,
      receipt_required: e.receipt_required?,
      transactions: transactions.map do |tx|
        { id: tx.id, date: tx.date&.iso8601, account: tx.cash_account&.name, label: tx.memo.presence || tx.counterpart.presence,
          amount_cents: tx.amount_cents.to_i, url: Administratio::ReactLinks.transaction(tx.id) }
      end,
      settled: transactions.any? && reconciled == e.total_incl_vat_cents.to_i.abs,
      accounts: transactions.filter_map(&:cash_account).uniq.sort_by(&:id).map { |c| Administratio::ExpensesView.account(c) },
      locked: e.fiscal_locked?,
      deletion: {
        possible: transactions.empty? && !e.fiscal_locked?,
        reason_required: e.deletion_reason_required?,
        refusal: (if transactions.any? then "rapprochee"
                  elsif e.fiscal_locked? then "exercice_cloture"
                  end)
      },
      journal: journal,
      links: {
        page: Administratio::ReactLinks.expense(e.id),
        edit: Administratio::ReactLinks.expense_to_edit(e.id),
        duplicate: Administratio::ReactLinks.new_expense(duplicate: e.id)
      }
    }
  end

  private

  def journal = Administratio::RecordJournal.rows(@e)
end
