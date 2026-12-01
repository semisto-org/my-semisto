# Les champs modifiables d'une note de frais kilométriques (2026-10-20), lus de
# la même façon par l'écran et par l'API : seules les clés ENVOYÉES s'écrivent.
#
#   • kilometers — « 95,5 » (écran) ou 95.5 (API) ;
#   • rate_cents (API) ou rate_euros « 0,42 » (écran) — le tarif par km ;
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
    attrs[:kilometers] = decimal(raw[:kilometers]) if raw.key?(:kilometers)
    if raw.key?(:rate_cents)
      attrs[:rate_cents] = raw[:rate_cents]
    elsif raw.key?(:rate_euros)
      euros = decimal(raw[:rate_euros])
      attrs[:rate_cents] = euros.is_a?(BigDecimal) ? (euros * 100).round : euros
    end
    attrs.merge!(raw.slice(:external_requester_name, :external_requester_email)) if claim.user_id.nil?
    attrs
  end

  # « 1 234,5 » → 1234.5. Une saisie illisible passe telle quelle : la validation
  # numérique du modèle la refuse avec son message.
  def self.decimal(value)
    return value if value.is_a?(Numeric)
    text = value.to_s.gsub(/[[:space:]]/, "").tr(",", ".")
    BigDecimal(text)
  rescue ArgumentError, TypeError
    value
  end
end
