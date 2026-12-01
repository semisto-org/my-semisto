# Sérialisation API d'une note de frais kilométriques Administratio (#372).
# Montants en CENTS (le stockage fait foi). `reference` est l'identifiant humain
# `KM-n` repris de Notion — la clé de rapprochement des historiques.
class MileageClaimResource
  include Alba::Resource

  root_key :mileage_claim, :mileage_claims

  attributes :id, :sequence_number, :rate_cents, :amount_cents,
             :period, :journey, :status, :decision_reason, :decided_at, :paid_on,
             :structure_id, # #405 — structure porteuse de la note (lecture)
             :user_id, :decided_by_id, :expense_id, :created_at, :updated_at

  attribute :reference, &:reference

  # Décimal en base (reprise Notion : 95,5 km) — un NOMBRE dans le JSON, pas la
  # chaîne qu'Alba rendrait pour un BigDecimal.
  attribute :kilometers do |claim|
    km = claim.kilometers.to_d
    km.frac.zero? ? km.to_i : km.to_f
  end

  attributes :external_requester_name, :external_requester_email

  attribute :requester do |claim|
    claim.requester_name # #1063 (ISC-968 c) — nom complet dans l'API
  end
end
