# Sérialisation API d'une recette Administratio. Montants en CENTS (le stockage
# fait foi). `notes` en texte brut. Miroir d'ExpenseResource — surface ouverte pour
# l'autonomie des corrections de données (mandat 2026-07-22).
class RevenueResource
  include Alba::Resource

  root_key :revenue, :revenues

  attributes :id, :name, :category, :legal_rubric, :status, :payment_method, :vat_rate,
             :date, :received_at, :amount_excl_vat_cents, :vat_cents,
             :total_incl_vat_cents, :vat_included, :contribution_cents,
             :structure_id, :contact_id, :pole_id, :project_id, :shop_sale_id,
             :created_at, :updated_at

  # Audit comptable 2026-10-20 — numéro de pièce (continu par structure et par
  # année ; nil tant que la pièce n'est pas entrée dans les comptes).
  attributes :piece_year, :piece_number
  attribute(:piece_reference) { |record| record.piece_reference }
  # 2026-10-21 — l'app est-elle la pièce justificative (comptoir, inscription,
  # cotisation) ? Sinon, la recette attend un justificatif.
  attributes :origine_interne
  attribute(:justificatif_manquant) { |record| record.justificatif_manquant? }

  # Lignes multi-taux (HT + taux par ligne) — vide pour une recette mono-taux.
  attribute :lines do |revenue|
    revenue.lines.map do |l|
      { id: l.id, label: l.label, amount_excl_vat_cents: l.amount_excl_vat_cents,
        vat_rate: l.vat_rate, vat_cents: l.vat_cents }
    end
  end

  # Ventilation par projet (montants HT en cents, 2026-09-28). `project_id`
  # ci-dessus reste le miroir (1re ventilation) pour les clients existants.
  attribute :allocations do |revenue|
    revenue.allocations.map do |a|
      { id: a.id, project_id: a.project_id, amount_cents: a.amount_cents, note: a.note }
    end
  end

  attribute :notes do |revenue|
    revenue.notes.to_plain_text
  end

  attribute :documents do |revenue|
    revenue.documents.attachments.map do |attachment|
      { id: attachment.id, filename: attachment.filename.to_s,
        content_type: attachment.content_type, byte_size: attachment.byte_size }
    end
  end
end
