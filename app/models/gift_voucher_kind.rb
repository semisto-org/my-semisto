# 2026-12-09 (Michael) : un type DE BON-CADEAU ACADEMY : ce qu'on peut offrir.
#
# Un bon vaut UNE PLACE (ou deux en duo) à n'importe quelle activité d'un type
# d'activité : une participation à une Semisto Experience au choix, une place à
# une Immersion de deux jours, une place à la Semaine Focus. Vendu à la place,
# il ne laisse jamais de solde à gérer, la décision qui a fait choisir ce
# modèle plutôt qu'un bon « en euros ».
#
# Le prix (`price_cents`) est TVAC, comme il s'affiche au public ; `vat_rate`
# sert à écrire la recette de la vente (un bon lié à un type d'activité est un
# « bon à usage unique » : la TVA est due à la vente, pas à l'utilisation).
#
# Réglage hub-scopé (patron PromoCode, ISC-204). Un type qui a déjà servi ne se
# supprime pas : on le désactive, il disparaît de la page d'achat.
class GiftVoucherKind < ApplicationRecord
  EDITABLE_ATTRIBUTES = %i[name description training_type_id price_euros duo_price_euros vat_rate duo active position].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :training_type
  has_many :gift_vouchers, dependent: :restrict_with_error

  normalizes :name, with: ->(v) { v.to_s.squish }
  normalizes :description, with: ->(v) { v.to_s.strip }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:position, :id) }

  validates :name, presence: true, length: { maximum: 120 }
  validates :description, length: { maximum: 600 }
  validates :price_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :duo_price_cents, numericality: { only_integer: true, greater_than: 0 }, if: :duo?
  validates :vat_rate, inclusion: { in: ->(kind) { kind.hub&.vat_rate_options || [] } }
  validate :training_type_of_the_hub

  # Le formulaire saisit des euros (« 50 » ou « 260,50 »).
  def price_euros = price_cents && (price_cents / 100.0)
  def price_euros=(value)
    self.price_cents = self.class.cents(value)
  end

  # Le prix du duo, TVAC, pour les deux places ensemble (Michael, 2026-12-10 :
  # un prix fixé par type, par exemple 90 € au lieu de 100 €).
  def duo_price_euros = duo_price_cents && (duo_price_cents / 100.0)
  def duo_price_euros=(value)
    self.duo_price_cents = self.class.cents(value)
  end

  def self.cents(value)
    raw = value.to_s.strip.tr(",", ".")
    raw.blank? ? nil : (BigDecimal(raw) * 100).round.to_i
  rescue ArgumentError
    nil
  end

  # Le prix d'un bon pour 1 ou 2 places : le duo a son propre prix.
  def price_for(places) = places.to_i == 2 && duo_price_cents ? duo_price_cents : price_cents * places.to_i

  def places_offered = duo? ? [ 1, 2 ] : [ 1 ]

  def used? = gift_vouchers.exists?

  private

  def training_type_of_the_hub
    errors.add(:training_type_id, :invalid) if training_type && training_type.hub_id != hub_id
  end
end
