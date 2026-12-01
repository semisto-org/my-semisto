# TVA (2026-10-22) — une régularisation (grille 61 ou 62) d'un trimestre, à l'API.
class VatAdjustmentResource
  include Alba::Resource
  root_key :vat_adjustment, :vat_adjustments
  attributes :id, :structure_id, :year, :quarter, :grid, :amount_cents, :reason
  attribute(:period) { |adjustment| adjustment.period.key }
end
