# Une photo d'une mission, avec sa légende (Michael : « des photos avec une
# légende par photo »). L'ordre (`position`) suit le formulaire.
class MissionPhoto < ApplicationRecord
  TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
  MAX_BYTES = 10.megabytes

  belongs_to :mission, inverse_of: :photos
  scope_regime :hub, via: :mission # ISC-204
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
