# Phase 6b.2 — sélection d'un pack PAR un participant à son inscription. Fidèle au
# legacy `academy/registration_pack` (registration ↔ pack + quantity + prix figé).
# Many-to-many participant ↔ pack : un participant peut prendre PLUSIEURS packs. Trace
# la RECETTE (débloque le reporting financier Academio). Exclue de l'API (recettes —
# surface API avec Administratio, Phase 8, comme Payment).
#
# `price_cents` = prix unitaire FIGÉ à la sélection (snapshot du prix du pack) ; le
# sous-total = `price_cents × quantity`. Les recettes historiques restent stables si le
# prix du pack change ensuite. Intégrité (ISC-204) : le participant et le pack doivent
# vivre sur la même activité (même bucket).
class RegistrationPack < ApplicationRecord
  belongs_to :participant
  belongs_to :training_pack

  before_validation :default_price_from_pack, on: :create

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :training_pack_id, uniqueness: { scope: :participant_id }
  validate :pack_on_same_activity_as_participant

  def price_euros = price_cents.to_i / 100.0
  def subtotal_cents = price_cents.to_i * quantity.to_i

  private

  def default_price_from_pack
    self.price_cents = training_pack&.price_cents if price_cents.blank? || price_cents.zero?
  end

  def pack_on_same_activity_as_participant
    return if participant.blank? || training_pack.blank?

    participant_bucket = participant.recording&.bucket_id
    pack_bucket        = training_pack.recording&.bucket_id
    return if participant_bucket.present? && pack_bucket.present? && participant_bucket == pack_bucket

    errors.add(:training_pack, :other_activity,
      message: I18n.t("errors.registration_pack.other_activity", default: "n'appartient pas à la même activité que le participant"))
  end
end
