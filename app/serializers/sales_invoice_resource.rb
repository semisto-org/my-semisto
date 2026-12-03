# Sérialisation API d'une facture de vente émise dans Administratif (2026-10-27).
# Montants en CENTS. `buyer` : le client tel qu'il sera (brouillon) ou figé
# (émise) ; `lines` : description, quantité, prix unitaire HT, taux, HT, dans
# l'ordre (`position`) ; `kind: "section"` = séparateur, sans montant ;
# `kind: "advance"` = acompte déduit (prix positif, HT négatif, `advance_revenue_id`).
class SalesInvoiceResource
  include Alba::Resource

  root_key :sales_invoice, :sales_invoices

  attributes :id, :kind, :status, :number, :title, :structure_id, :contact_id, :pole_id, :revenue_id,
             :issue_date, :due_date, :issued_at, :buyer_reference, :note, :prices_include_vat,
             :amount_excl_vat_cents, :vat_cents, :total_incl_vat_cents, :created_at, :updated_at,
             :sent_at, :delivery_channel, :delivery_address, :delivery_status, :deliveries, :delivery_error,
             :credited_invoice_id

  attribute(:label) { |invoice| invoice.label }
  attribute(:buyer) { |invoice| invoice.buyer }
  attribute(:structured_communication) { |invoice| invoice.structured_communication }
  attribute(:vat_breakdown) { |invoice| invoice.vat_breakdown.map { |g| g.except(:percent) } }
  attribute(:lines) do |invoice|
    invoice.ordered_lines.map do |l|
      { id: l.id, kind: l.kind, position: l.position, description: l.description, quantity: l.quantity.to_s,
        unit_price_cents: l.unit_price_cents, vat_rate: l.vat_rate, amount_excl_vat_cents: l.amount_excl_vat_cents,
        advance_revenue_id: l.advance_revenue_id }
    end
  end
  attribute(:issue_blockers) { |invoice| invoice.draft? ? invoice.issue_blockers : [] }
  attribute(:send_blockers) { |invoice| invoice.issued? ? SalesInvoiceDelivery.new(invoice).blockers : [] }
  attribute(:pdf_url) do |invoice|
    next nil unless invoice.pdf.attached?
    Rails.application.routes.url_helpers.rails_blob_path(invoice.pdf, disposition: "inline", only_path: true)
  end
end
