# 2026-11-04 — LES NOUVELLES D'UNE MISSION (Food Forest Heroes, étape 4) : un
# mot et une photo, écrits par un Hero, le référent ou un admin. Le 25 du
# mois, les Heroes d'une mission sans nouvelles du mois reçoivent un rappel.
class MissionUpdate < ApplicationRecord
  PHOTO_TYPES = MissionPhoto::TYPES
  MAX_PHOTO = 10.megabytes

  belongs_to :mission, inverse_of: :updates
  scope_regime :hub, via: :mission # ISC-204
  belongs_to :author, class_name: "Member", optional: true

  has_rich_text :body
  has_one_attached :photo

  before_validation { self.month ||= Date.current.beginning_of_month }

  validate :body_present
  validate :photo_ok

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :of_month, ->(date) { where(month: date.beginning_of_month) }

  private

  def body_present
    errors.add(:body, :blank) if body.blank? || body.to_plain_text.squish.empty?
  end

  def photo_ok
    return unless photo.attached?
    errors.add(:photo, :not_an_image) unless PHOTO_TYPES.include?(photo.blob.content_type)
    errors.add(:photo, :too_big) if photo.blob.byte_size > MAX_PHOTO
  end
end
