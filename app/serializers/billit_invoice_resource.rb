# Sérialisation API d'une facture de vente Billit à traiter (2026-10-20).
# Montants en CENTS (négatifs pour une note de crédit). `candidates` (show
# seulement) : les recettes proposées au rattachement, la plus probable en tête.
class BillitInvoiceResource
  include Alba::Resource

  root_key :billit_invoice, :billit_invoices

  attributes :id, :billit_order_id, :order_number, :kind, :title, :counterparty, :order_date,
             :paid, :paid_date, :amount_excl_vat_cents, :vat_cents, :total_incl_vat_cents, :vat_rate,
             :status, :revenue_id, :processed_by_id, :processed_at, :created_at,
             :direction, :expense_id, :vat_groups, :counterparty_vat, :counterparty_email,
             :counterparty_country, :payment_reference, :peppol

  attribute(:name) { |invoice| invoice.name }
  attribute(:document_url) do |invoice|
    next nil unless invoice.document.attached?
    Rails.application.routes.url_helpers.rails_blob_path(invoice.document, disposition: "inline", only_path: true)
  end

  attribute :candidates, if: proc { params[:candidates] } do |invoice|
    next [] unless invoice.pending?
    if invoice.cost?
      next invoice.propositions.map do |p|
        e = p.record
        { id: e.id, name: e.name, date: e.invoice_date, total_incl_vat_cents: e.total_incl_vat_cents,
          status: e.status, piece_reference: e.piece_reference, supplier: p.tiers,
          score: p.score, niveau: p.niveau, raisons: p.raisons, alertes: p.alertes }
      end
    end
    invoice.candidates.map do |r|
      { id: r.id, name: r.name, date: r.date, total_incl_vat_cents: r.total_incl_vat_cents,
        status: r.status, piece_reference: r.piece_reference }
    end
  end
end
