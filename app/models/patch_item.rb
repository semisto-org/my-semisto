# 7b.4-V1 — une ligne de composition d'un patch : « {quantité} × {item de
# palette} ». La QUANTITÉ est la saisie maître (D5) ; la densité s'en déduit via
# la surface du patch. L'appartenance de l'item à la palette du MÊME projet et
# l'unicité par patch sont gardées sur la SPINE (Recording), pas ici : web et
# API composent par le même chemin.
class PatchItem < ApplicationRecord
  include Recordable

  belongs_to :palette_item

  validates :quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def patch
    parent&.recordable_type == "Patch" ? parent.recordable : nil
  end

  # Densité résultante (plants/m²) — nil tant que le patch n'est pas mesurable.
  def density
    area = patch&.area_m2
    return nil if area.nil? || area.zero?
    (quantity / area).round(2)
  end
end
