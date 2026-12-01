# Phase 7 — photo d'une fiche botanique (polymorphe). Image portée par
# ActiveStorage (`image`) OU par une URL externe (`url`, cas de l'import legacy).
module Plant
  class Photo < ApplicationRecord
    self.table_name = "plant_photos"

    ROLES = %w[flower fruit foliage habit general].freeze

    scope_regime :global # ISC-204

    belongs_to :target, polymorphic: true, inverse_of: :photos
    belongs_to :contributor, class_name: "Plant::Contributor", optional: true

    has_one_attached :image

    validates :role, inclusion: { in: ROLES }, allow_nil: true
    validate :image_or_url_present

    # URL d'affichage : blob ActiveStorage si présent, sinon l'URL externe importée.
    def display_url
      return url if url.present?
      Rails.application.routes.url_helpers.rails_blob_path(image, only_path: true) if image.attached?
    end

    private

    def image_or_url_present
      return if url.present? || image.attached?
      errors.add(:base, :photo_needs_source)
    end
  end
end
