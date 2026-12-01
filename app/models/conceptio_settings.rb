# Vague DEVIS — LA POLITIQUE COMMERCIALE de Conceptio, par hub.
#
# Quatre nombres, tranchés par Michael le 2026-08-12 : le coefficient qui
# transforme un prix de lot pépinière en prix de vente d'un plant (×1,5), la
# validité d'un devis (60 jours), l'acompte demandé à la commande (50 %) et le
# délai de paiement (30 jours).
#
# Ils vivent avec les autres réglages de la lentille (`hubs.settings`) plutôt
# qu'en constantes : une équipe design qui change de politique tarifaire ne
# devrait pas avoir besoin d'un déploiement. Ils sont lus au moment de PROPOSER
# un devis ; une fois le devis écrit, ses termes sont les siens et ne bougent
# plus (voir `quotes.deposit_percent`, figé à la création) — sinon un devis
# envoyé se relirait avec les règles d'aujourd'hui.
class ConceptioSettings
  KEY = "conceptio_quotes".freeze

  DEFAULTS = {
    "price_coefficient" => 1.5,   # réponse 3 — prix du lot pépinière × 1,5
    "validity_days" => 60,        # réponse 6
    "deposit_percent" => 50,      # réponse 7 — acompte à la commande
    "payment_days" => 30          # réponse 8 — délai de paiement des CGV
  }.freeze

  # Bornes de saisie : un coefficient à 0 viderait les devis, un acompte à 200 %
  # n'existe pas. On borne plutôt que de refuser — le formulaire reste passant.
  BOUNDS = {
    "price_coefficient" => (0.1..10.0),
    "validity_days" => (1..365),
    "deposit_percent" => (0..100),
    "payment_days" => (0..180)
  }.freeze

  def self.for(hub)
    stored = hub&.settings.is_a?(Hash) ? (hub.settings[KEY] || {}) : {}
    DEFAULTS.merge(stored.slice(*DEFAULTS.keys))
  end

  def self.price_coefficient(hub) = self.for(hub)["price_coefficient"].to_f
  def self.validity_days(hub) = self.for(hub)["validity_days"].to_i
  def self.deposit_percent(hub) = self.for(hub)["deposit_percent"].to_i
  def self.payment_days(hub) = self.for(hub)["payment_days"].to_i

  def self.store!(hub, values)
    cleaned = DEFAULTS.each_with_object({}) do |(key, fallback), acc|
      raw = values[key]
      next if raw.blank?
      number = key == "price_coefficient" ? raw.to_s.tr(",", ".").to_f : raw.to_i
      acc[key] = number.clamp(BOUNDS.fetch(key))
    rescue ArgumentError, TypeError
      acc[key] = fallback
    end
    hub.update!(settings: (hub.settings || {}).merge(KEY => cleaned))
  end
end
