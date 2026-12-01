# 7b.4-V1.x T3 (ISC-520) — une ligne de devis : ce qu'on facture, en combien,
# à quel prix. Enfant de spine de son `Quote` ; le total est un produit, jamais
# une saisie (on ne peut pas se tromper de multiplication).
class QuoteLine < ApplicationRecord
  include Recordable

  validates :description, presence: true
  validates :quantity, numericality: true
  validates :unit_price_cents, numericality: { only_integer: true }
  # Le corollaire de `Quote#editable?`, posé ici pour que l'API privée le
  # rencontre comme l'écran : une ligne d'un devis sorti du brouillon ne bouge
  # plus. On révise en créant une nouvelle version.
  validate :quote_still_open, on: :update

  def total_cents = (quantity * unit_price_cents).round

  # Un prix saisi en euros (« 12,50 » comme « 12.50 ») → des centimes entiers.
  # Une seule conversion pour l'écran et l'API.
  def self.cents(value) = (value.to_s.tr(",", ".").to_d * 100).round

  # Parité interface ↔ API — l'édition en place d'une ligne. La désignation ne
  # se vide pas ; les autres clés s'écrivent dès qu'elles sont présentes. Le
  # verrou du devis figé est la validation `quote_still_open`.
  def reviser!(attrs)
    attrs = attrs.to_h.stringify_keys
    changes = {}
    changes[:description] = attrs["description"] if attrs["description"].present?
    changes[:quantity] = attrs["quantity"] if attrs.key?("quantity")
    changes[:unit] = attrs["unit"] if attrs.key?("unit")
    changes[:unit_price_cents] = self.class.cents(attrs["unit_price"]) if attrs.key?("unit_price")
    update!(changes)
  end

  def quote = recording&.parent&.recordable

  private

  def quote_still_open
    parent = quote
    return if parent.nil? || parent.editable?
    errors.add(:base, :quote_locked)
  end
end
