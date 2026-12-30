# A photo of a venue with its caption (Michael, 2026-12-30). The first one, by
# `position`, is the venue's cover.
class TrainingLocationPhoto < ApplicationRecord
  TYPES = MissionPhoto::TYPES
  MAX_BYTES = 15.megabytes
  MAX_PER_VENUE = 20

  belongs_to :training_location, inverse_of: :photos
  scope_regime :hub, via: :training_location # ISC-204
  has_one_attached :image

  validates :caption, length: { maximum: 200 }
  validate :an_image

  private

  def an_image
    return errors.add(:image, :blank) unless image.attached?
    errors.add(:image, :not_an_image) unless TYPES.include?(image.blob.content_type)
    errors.add(:image, :too_big) if image.blob.byte_size > MAX_BYTES
  end
end
