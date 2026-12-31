# ISC-1536 / ISC-1545 — LES DEUX RÉGLAGES de la lentille Finances, par hub.
#
# Même patron que `ConceptioSettings` : ils vivent dans `hubs.settings` plutôt
# qu'en constantes, parce qu'une équipe qui décide de changer son seuil de
# sécurité ne devrait pas avoir besoin d'un déploiement.
#
#   • `safety_months` — le seuil de sécurité, en MOIS de charges courantes. Il
#     fait basculer la phrase d'état d'En bref et colore la projection.
#   • `reference_hourly_rate_cents` — le taux horaire de référence du Design
#     Lab. VIDE PAR DÉFAUT, et c'est voulu : tant que l'équipe ne l'a pas fixé,
#     aucun écran ne trace de repère ni ne valorise une heure. Une valeur
#     inventée ici se lirait comme une décision que personne n'a prise.
module Financio
  class Settings
    KEY = "financio".freeze

    DEFAULTS = {
      "safety_months" => 3,
      "reference_hourly_rate_cents" => nil
    }.freeze

    BOUNDS = {
      "safety_months" => (0.5..24.0),
      "reference_hourly_rate_cents" => (100..100_000)
    }.freeze

    def self.for(hub)
      stored = hub&.settings.is_a?(Hash) ? (hub.settings[KEY] || {}) : {}
      DEFAULTS.merge(stored.slice(*DEFAULTS.keys))
    end

    def self.safety_months(hub) = self.for(hub)["safety_months"].to_f

    # nil tant que l'équipe ne l'a pas posé — jamais 0, jamais un défaut.
    def self.reference_hourly_rate_cents(hub)
      value = self.for(hub)["reference_hourly_rate_cents"]
      value.present? ? value.to_i : nil
    end

    # Une saisie refusée : le code nomme le réglage, le message le dit en
    # clair. L'API la rend en 422 nommé, l'écran v1 en alerte.
    class Invalid < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    # Le taux horaire tel qu'on le SAISIT (« 85 », « 85,50 », « 1 250 ») →
    # centimes, nil si vide. Lu par `EnteredAmount`, comme tout montant tapé ;
    # une seule conversion pour l'écran v1, l'API et l'écran v2. Ce qui ne se
    # lit pas, zéro, un négatif ou un taux hors bornes est REFUSÉ (`Invalid`),
    # jamais ramené à 1,00 €.
    def self.rate_cents_from_euros(raw)
      return nil if raw.blank?

      cents = EnteredAmount.cents(raw)
      bounds = BOUNDS["reference_hourly_rate_cents"]
      return cents if cents && bounds.cover?(cents)

      raise Invalid.new("invalid_hourly_rate",
                        I18n.t("financio.settings.errors.hourly_rate",
                               min: format_euros(bounds.min), max: format_euros(bounds.max)))
    end

    # Le seuil de sécurité saisi (« 4 », « 4,5 ») → un nombre de mois, par
    # pas de 0,5, dans les bornes. Le reste est refusé (`Invalid`).
    def self.safety_months_from(raw)
      months = EnteredAmount.cents(raw)
      bounds = BOUNDS["safety_months"]
      return months / 100.0 if months && (months % 50).zero? && bounds.cover?(months / 100.0)

      raise Invalid.new("invalid_safety_months", I18n.t("financio.settings.errors.safety_months"))
    end

    def self.format_euros(cents) = ActiveSupport::NumberHelper.number_to_delimited(cents / 100, delimiter: " ")

    # Écrit les réglages saisis. Une valeur vide REMET le défaut (le taux
    # redevient « non fixé »). Une valeur illisible ou hors bornes lève
    # `Invalid` et rien n'est écrit : ni ramenée dans les bornes, ni à moitié.
    # `reference_hourly_rate_cents` arrive en centimes (déjà lus par
    # `rate_cents_from_euros`).
    def self.update!(hub, attrs)
      current = (hub.settings.is_a?(Hash) ? hub.settings : {}).dup
      stored = (current[KEY] || {}).dup
      attrs.to_h.stringify_keys.slice(*DEFAULTS.keys).each do |key, raw|
        if raw.blank?
          stored.delete(key)
        elsif key == "safety_months"
          stored[key] = safety_months_from(raw)
        else
          cents = Integer(raw, exception: false)
          unless cents && BOUNDS[key].cover?(cents)
            raise Invalid.new("invalid_hourly_rate",
                              I18n.t("financio.settings.errors.hourly_rate",
                                     min: format_euros(BOUNDS[key].min), max: format_euros(BOUNDS[key].max)))
          end
          stored[key] = cents
        end
      end
      current[KEY] = stored
      hub.update!(settings: current)
    end
  end
end
