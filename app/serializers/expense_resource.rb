# Sérialisation API d'une dépense Administratio. Montants en CENTS (le stockage
# fait foi ; pas d'arrondi de transport). `notes` est rendu en texte brut : c'est
# le champ librement lisible par les routines d'import.
class ExpenseResource
  include Alba::Resource

  root_key :expense, :expenses

  attributes :id, :name, :supplier, :supplier_contact_id, :expense_type, :status,
             :payment_type, :billing_zone, :vat_rate, :invoice_date, :payment_date,
             :amount_excl_vat_cents, :vat_cents, :total_incl_vat_cents, :vat_included,
             :structure_id, :pole_id, :project_id, :category, :paid_by, :reimbursed, :external_ref,
             :eu_vat_rate, :eu_vat_cents, :supply_nature, :created_at, :updated_at

  # Audit comptable 2026-10-20 — numéro de pièce (continu par structure et par
  # année ; nil tant que la pièce n'est pas entrée dans les comptes).
  attributes :piece_year, :piece_number
  attribute(:piece_reference) { |record| record.piece_reference }
  attribute(:justificatif_manquant) { |record| record.justificatif_manquant? } # 2026-10-21

  # Lignes multi-taux (HT + taux par ligne) — vide pour une dépense mono-taux.
  attribute :vat_lines do |expense|
    expense.lines.map { |l| { label: l.label, amount_excl_vat_cents: l.amount_excl_vat_cents, vat_rate: l.vat_rate, vat_cents: l.vat_cents } }
  end

  # Ventilation par projet (montants HT en cents). `project_id` ci-dessus reste le
  # miroir déprécié (1re ventilation) pour les clients existants.
  attribute :allocations do |expense|
    expense.allocations.map do |a|
      { id: a.id, project_id: a.project_id, amount_cents: a.amount_cents, note: a.note,
        budget_line_id: a.budget_line_id, budget_line_settled: a.budget_line_settled }
    end
  end

  attribute :notes do |expense|
    expense.notes.to_plain_text
  end

  # #389 — compat : `document_*` reflètent la PREMIÈRE pièce. `documents` liste tout.
  attribute :document_attached do |expense|
    expense.documents.attached?
  end

  attribute :documents do |expense|
    expense.documents.attachments.map do |attachment|
      { id: attachment.id, filename: attachment.filename.to_s,
        content_type: attachment.content_type, byte_size: attachment.byte_size }
    end
  end

  attribute :document_filename do |expense|
    expense.documents.attachments.first&.filename.to_s if expense.documents.attached?
  end
end
