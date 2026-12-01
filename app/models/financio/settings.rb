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

    # Le taux horaire tel qu'on le SAISIT (« 85 », « 85,50 ») → centimes, nil
    # si vide. Une seule conversion pour l'écran des Réglages et l'API
    # (`PATCH /api/v1/hub_settings/finances`) : deux écritures du même calcul
    # auraient fini par arrondir différemment.
    def self.rate_cents_from_euros(raw)
      rate = raw.to_s.tr(",", ".").strip
      rate.present? ? (rate.to_f * 100).round : nil
    end

    # Écrit les réglages saisis. Une valeur vide REMET le défaut (le taux
    # redevient « non fixé ») ; une valeur hors bornes est ramenée dans les
    # bornes plutôt que refusée — le formulaire reste passant.
    def self.update!(hub, attrs)
      current = (hub.settings.is_a?(Hash) ? hub.settings : {}).dup
      stored = (current[KEY] || {}).dup
      attrs.to_h.stringify_keys.slice(*DEFAULTS.keys).each do |key, raw|
        if raw.blank?
          stored.delete(key)
        else
          value = key == "safety_months" ? raw.to_s.tr(",", ".").to_f : raw.to_i
          stored[key] = value.clamp(BOUNDS[key].min, BOUNDS[key].max)
        end
      end
      current[KEY] = stored
      hub.update!(settings: current)
    end
  end
end
