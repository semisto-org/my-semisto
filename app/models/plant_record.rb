# 7b.4-V1.x T9 (ISC-533, PRD §6.10) — une plante RÉELLEMENT plantée. C'est la
# vérité du terrain face au plan : le plan dit ce qu'on voulait, le registre dit
# ce qui pousse. L'écart entre les deux est l'information la plus utile du suivi.
class PlantRecord < ApplicationRecord
  include Recordable

  STATUSES = %w[alive struggling dead replaced].freeze

  belongs_to :plant_marker, optional: true
  belongs_to :palette_item, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :health_score, numericality: { in: 0..100 }

  # Le registre se lit espèce par espèce, et dans l'ordre des numéros — trier
  # sur le libellé mettait « n° 207 » entre le 2 et le 3.
  def sort_key
    [ palette_item&.display_name.presence || plant_marker&.display_species.to_s,
      plant_marker&.number || Float::INFINITY ]
  end

  def alive? = status == "alive"

  # Parité interface ↔ API — la mise à jour d'une plante du registre, depuis le
  # suivi comme depuis l'API. Un statut inconnu est ignoré (le sélecteur n'en
  # propose pas d'autre), la santé est bornée à 0..100, les notes se posent dès
  # que la clé est présente (vide = effacer).
  def suivre!(attrs)
    attrs = attrs.to_h.stringify_keys
    changes = {}
    changes[:status] = attrs["status"] if STATUSES.include?(attrs["status"])
    changes[:health_score] = attrs["health_score"].to_i.clamp(0, 100) if attrs["health_score"].present?
    changes[:notes] = attrs["notes"] if attrs.key?("notes")
    update!(changes)
  end
  def gone? = %w[dead replaced].include?(status)
  def status_label = I18n.t("conceptio.followup.statuses.#{status}")

  # « Châtaignier » quatre fois de suite ne désigne personne. Un jardin porte
  # plusieurs plants de la même espèce, et le suivi parle d'un individu : celui
  # qui souffre, celui qu'on a remplacé. Le numéro du marqueur — celui qui est
  # écrit sur le plan et, souvent, sur l'étiquette au pied de l'arbre — est ce
  # qui permet de retrouver le bon en marchant dans le terrain.
  def display_name
    base = palette_item&.display_name.presence || plant_marker&.display_species.presence ||
           I18n.t("conceptio.followup.unnamed_plant")
    number = plant_marker&.number
    number ? I18n.t("conceptio.followup.numbered_plant", name: base, number: number) : base
  end
end
