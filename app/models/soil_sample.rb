# 7b.4-V1.x T1 (ISC-516) — un échantillon de sol prélevé sur le site. Le drapeau
# « polluant » n'est pas un détail : c'est la seule donnée qui peut arrêter un
# projet de jardin-forêt nourricier (trame méthodo « Relevé / Analyse de sol
# (! polluants) »).
class SoilSample < ApplicationRecord
  include Recordable

  LAB_STATUSES = %w[pending sent received].freeze

  validates :lab_status, inclusion: { in: LAB_STATUSES }
  validates :depth_cm, numericality: { greater_than: 0, less_than_or_equal_to: 500 }, allow_nil: true

  def received? = lab_status == "received"

  # Les résultats de labo qu'on saisit, case par case.
  RESULT_KEYS = %w[ph organic_matter texture nitrogen phosphorus potassium heavy_metals].freeze

  # Parité interface ↔ API — l'écriture d'une ligne du registre, depuis l'écran
  # (autosave) comme depuis l'API. Deux gestes : un RÉSULTAT (`result_key` +
  # `value`, clé hors liste → RecordNotFound, comme une route inconnue), ou les
  # attributs de la ligne (statut labo, drapeau polluant, profondeur, lieu).
  def enregistrer!(attrs)
    attrs = attrs.to_h.stringify_keys
    if attrs["result_key"].present?
      raise ActiveRecord::RecordNotFound unless RESULT_KEYS.include?(attrs["result_key"])

      return update!(results: results.merge(attrs["result_key"] => attrs["value"].to_s))
    end

    changes = {}
    changes[:lab_status] = attrs["lab_status"] if LAB_STATUSES.include?(attrs["lab_status"])
    changes[:pollutant_flag] = ActiveModel::Type::Boolean.new.cast(attrs["pollutant_flag"]) unless attrs["pollutant_flag"].nil?
    changes[:depth_cm] = attrs["depth_cm"].presence if attrs.key?("depth_cm")
    changes[:location_label] = attrs["location_label"].to_s if attrs.key?("location_label")
    update!(changes)
  end

  def result(key) = results[key.to_s].to_s
end
