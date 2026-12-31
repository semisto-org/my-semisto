# Les champs modifiables d'une note de frais kilométriques (2026-10-20), lus de
# la même façon par l'écran et par l'API : seules les clés ENVOYÉES s'écrivent.
#
#   • kilometers : « 95,5 » (écran) ou 95.5 (API), une décimale au plus ;
#   • rate_cents (API) ou rate_euros « 0,42 » (écran), le tarif par km ;
#   • period, journey ;
#   • external_requester_name / _email — seulement pour une note SANS compte
#     (reprise Notion) : le demandeur d'une note de membre ne se réécrit pas.
#
# Le montant n'est jamais saisi : le modèle le recalcule (km × tarif), et le
# fige dès qu'une dépense est liée.
module MileageClaimEdit
  KEYS = %i[kilometers rate_cents rate_euros period journey external_requester_name external_requester_email].freeze

  def self.attributes(params, claim)
    raw = params.permit(*KEYS).to_h.symbolize_keys
    attrs = raw.slice(:period, :journey)
    # Lus par le modèle (`EnteredAmount`) : une saisie illisible y est refusée.
    attrs[:kilometers_saisis] = raw[:kilometers] if raw.key?(:kilometers)
    if raw.key?(:rate_cents)
      attrs[:rate_cents] = raw[:rate_cents]
    elsif raw.key?(:rate_euros)
      attrs[:rate_euros] = raw[:rate_euros]
    end
    attrs.merge!(raw.slice(:external_requester_name, :external_requester_email)) if claim.user_id.nil?
    attrs
  end
end
