# v2 : les factures d'achat reçues par Peppol (A11, `/app/administration/peppol`),
# telles que l'écran v1 `administratio/peppol_invoices` les montre : deux vues
# (« À traiter », « Traitées ») avec leurs comptes, la file entière dans un
# tableau (pas de pagination, sous un plafond), et pour une facture (`record_sheet`)
# ce que la facture dit, les dépenses proposées au rattachement (notées par le
# MÊME moteur, `BillitInvoice::ProposalsList`), la recherche libre d'une autre
# dépense et les gestes permis.
#
# La boîte Peppol est une file du hub, sans structure ni exercice (comme en
# v1) : seule la direction `cost` (les achats) y entre. Le verrou d'exercice
# est dit d'avance : créer la dépense dans un exercice clôturé, ou rattacher à
# une dépense d'un exercice clôturé, serait refusé par la pièce
# (`FiscalYearGuarded`) ; la fiche le signale et l'écran n'offre pas le geste.
class Administratio::PeppolView
  VIEWS = %w[to_process processed].freeze
  CAP = 2_000
  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  attr_reader :view

  def initialize(hub:, user:, view: nil)
    @hub = hub
    @user = user
    @view = view.presence_in(VIEWS) || "to_process"
  end

  def invoices = @hub.billit_invoices.cost

  def as_json(*)
    to_process = invoices.pending.count
    processed = invoices.processed.count
    scope = if view == "processed"
      invoices.processed.order(processed_at: :desc, id: :desc).includes(:expense, :processed_by)
    else
      invoices.pending.recent.with_attached_document
    end
    total = view == "processed" ? processed : to_process
    rows = scope.limit(CAP).to_a
    {
      view: view,
      counts: { to_process: to_process, processed: processed },
      columns: columns,
      rows: rows.map { |f| view == "processed" ? processed_row(f) : to_process_row(f) },
      total: total, cap: CAP, truncated: total > rows.size,
      totals: { ttc_cents: scope.unscope(:order, :includes).sum(:total_incl_vat_cents).to_i }
    }
  end

  # La fiche d'une facture du hub : ce qu'elle dit, et selon son état les
  # propositions et la recherche (`q`), ou ce qui en est sorti.
  def record_sheet(invoice, q: nil)
    q = q.to_s.strip.presence
    body = {
      id: invoice.id,
      name: invoice.name,
      status: { key: invoice.status, label: status(invoice) },
      date: invoice.order_date&.iso8601,
      number: invoice.order_number.presence,
      subject: invoice.title.presence,
      communication: invoice.payment_reference.presence,
      supplier: { name: invoice.counterparty.presence, vat: invoice.counterparty_vat.presence,
                     email: invoice.counterparty_email.presence, pays: invoice.counterparty_country.presence },
      ht_cents: invoice.amount_excl_vat_cents.to_i, vat_cents: invoice.vat_cents.to_i, ttc_cents: invoice.total_incl_vat_cents.to_i,
      vat_groups: Array(invoice.vat_groups).map do |g|
        { rate: "#{g["rate"].to_s.tr(".", ",")} %", ht_cents: g["excl_cents"].to_i, vat_cents: g["vat_cents"].to_i }
      end,
      credit_note: invoice.credit_note?,
      received: (if invoice.peppol?
                I18n.t("administratio.peppol_invoices.#{invoice.via_recommand? ? "recue_recommand" : "recue_peppol"}")
                 end),
      payment: payment(invoice),
      pdf: pdf(invoice),
      processing: processing(invoice),
      gestures: { create: invoice.pending?, attach: invoice.pending?, dismiss: invoice.pending?, put_back: invoice.ignored? }
    }
    return body unless invoice.pending?

    body.merge(
      creation_lock: creation_lock(invoice),
      proposals: invoice.proposals.each_with_index.map do |p, i|
        proposal(invoice, p, best: i.zero? && !p.weak?)
      end,
      search_query: { q: q, results: invoice.search_candidates(q).map { |e| expense(invoice, e) } }
    )
  end

  private

  def columns
    table = view == "processed" ? "peppol_traitees" : "peppol_a_traiter"
    Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(@user, table), table)
  end

  def to_process_row(f)
    {
      id: f.id, date: f.order_date&.iso8601, supplier: f.counterparty.presence || f.name,
      vat: f.counterparty_vat.presence, number: f.order_number.presence, subject: f.title.presence,
      ttc_cents: f.total_incl_vat_cents.to_i, credit_note: f.credit_note?,
      payment: payment(f), pdf: f.document.attached?
    }
  end

  def processed_row(f)
    {
      id: f.id, date: f.order_date&.iso8601, name: f.name, supplier: f.counterparty.presence,
      number: f.order_number.presence, status: { key: f.status, label: status(f) },
      by: f.processed_by&.full_name, processed_on: f.processed_at&.to_date&.iso8601,
      ttc_cents: f.total_incl_vat_cents.to_i, credit_note: f.credit_note?,
      expense: f.expense && { id: f.expense.id, name: f.expense.name, url: expense_url(f.expense) },
      put_back: f.ignored?
    }
  end

  def status(f) = f.pending? ? I18n.t("administratio.peppol_invoices.onglet_a_traiter") : I18n.t("administratio.peppol_invoices.statut.#{f.status}")

  def payment(f)
    return { paid: false, label: I18n.t("administratio.peppol_invoices.a_payer") } unless f.paid?
    label = f.paid_date ? I18n.t("administratio.peppol_invoices.payee_le", date: f.paid_date.strftime("%d/%m/%Y")) : I18n.t("administratio.peppol_invoices.payee")
    { paid: true, label: label }
  end

  def pdf(f)
    return nil unless f.document.attached?
    { name: f.document.filename.to_s, url: PATHS.rails_blob_path(f.document, disposition: "inline", only_path: true) }
  end

  def processing(f)
    return nil if f.pending?
    { by: f.processed_by&.full_name, le: f.processed_at&.to_date&.iso8601,
      expense: f.expense && { id: f.expense.id, name: f.expense.name, url: expense_url(f.expense) } }
  end

  # La dépense créée depuis la facture naît dans la structure par défaut du
  # hub, datée de la facture : un exercice clôturé l'y refuserait.
  def creation_lock(f)
    structure = Structure.default_for(@hub)
    year = structure && FiscalYear.closed_covering(structure.id, f.order_date || Date.current)
    year && lock_message(year)
  end

  def lock_message(year)
    Expense.new.tap { |e| e.errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name) }.errors.full_messages.first
  end

  def proposal(invoice, p, best:)
    e = p.record
    expense(invoice, e).merge(
      supplier: p.party, reference: p.reference, gap_cents: p.gap_cents,
      level: { key: p.level.to_s, label: I18n.t("administratio.reconciliation.niveau.#{p.level}") },
      reasons: p.reasons, alerts: p.alerts, best: best
    )
  end

  # Une dépense candidate : ce que la v1 en montre, son lien (le tiroir de la
  # liste v2) et son verrou d'exercice.
  def expense(invoice, e)
    date = e.invoice_date
    year = e.closed_fiscal_year
    {
      id: e.id, name: e.name.presence || "Sans libellé", date: date&.iso8601,
      gap: date && H.peppol_gap(date, invoice.order_date),
      supplier: e.supplier_contact&.display_name.presence || e.supplier.presence,
      reference: e.piece_reference.presence,
      status: { key: e.status, label: H.expense_status_badge(e.status).last },
      ttc_cents: e.total_incl_vat_cents.to_i, gap_cents: e.total_incl_vat_cents.to_i.abs - invoice.total_incl_vat_cents.to_i.abs,
      justifiee: e.documents.attached?,
      url: expense_url(e),
      lock: year && lock_message(year)
    }
  end

  def expense_url(e)
    year = (e.invoice_date || e.created_at&.to_date)&.year
    "/app/administration/expenses?#{{ fiscal_year: year, record: e.id }.compact.to_query}"
  end
end
