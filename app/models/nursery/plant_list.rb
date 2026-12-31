module Nursery
  # The list of plants the nursery offers, as its team writes it (Michael,
  # 2026-12-24): « On doit y retrouver la liste de plants disponibles à la
  # pépinière et un formulaire de contact ». One row per publication; members
  # read the latest one of the hubs where their membership is in order.
  #
  # Not the frozen online shop (`Nursery::FreezeSwitch`, stock batches, cart, orders):
  # nothing is reserved here, a request is an e-mail to the nursery.
  #
  # sections: [{ name, price_note, plants: [{ name, variety, latin, quantity,
  # status, note }] }]. The real list never enters this public repository: it
  # is published through the API (`PUT /nursery/plant_list`).
  class PlantList < ApplicationRecord
    self.table_name = "nursery_plant_lists"

    STATUSES = %w[available growing].freeze
    SECTIONS_MAX = 40
    PLANTS_MAX = 2000
    TEXT_MAX = 300

    belongs_to :hub
    scope_regime :hub # ISC-204
    belongs_to :contact_member, class_name: "Member", optional: true

    normalizes :name, with: ->(value) { value.strip }
    normalizes :contact_email, with: ->(value) { value.strip.downcase }

    validates :name, presence: true, length: { maximum: TEXT_MAX }
    validates :published_on, presence: true
    validates :contact_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
    validate :sections_well_formed

    scope :latest_first, -> { order(published_on: :desc, id: :desc) }

    # The list a member reads: the latest one of the hubs where the membership is
    # paid (every membership's hub while impersonating).
    def self.for_member(member, any_membership: false)
      enrollments = member.member_enrollments
      enrollments = enrollments.select(&:in_good_standing?) unless any_membership
      where(hub_id: enrollments.map(&:hub_id)).latest_first.first
    end

    # Keeps the known keys only, trimmed; blank ones are left out.
    def sections=(value)
      super(value.is_a?(Array) ? value.map { |section| clean_section(section) } : value)
    end

    def plants_count = sections.sum { |section| section["plants"].size }

    private

    def clean_section(section)
      return section unless section.respond_to?(:to_h)

      section = section.to_h.stringify_keys
      plants = section["plants"]
      text(section, "name", "price_note").merge("plants" => plants.is_a?(Array) ? plants.map { |plant| clean_plant(plant) } : [])
    end

    def clean_plant(plant)
      return {} unless plant.respond_to?(:to_h)

      plant = plant.to_h.stringify_keys
      clean = text(plant, "name", "variety", "latin", "note", "status")
      quantity = Integer(plant["quantity"], exception: false)
      quantity ? clean.merge("quantity" => quantity) : clean
    end

    def text(source, *keys)
      source.slice(*keys).transform_values { |value| value.to_s.squish }.compact_blank
    end

    def sections_well_formed
      return errors.add(:sections, :blank) unless sections.is_a?(Array) && sections.any?
      return errors.add(:sections, :invalid) unless sections.all? { |section| section.is_a?(Hash) && section["name"].present? && section["plants"].any? }
      return errors.add(:sections, :too_long, count: PLANTS_MAX) if sections.size > SECTIONS_MAX || plants_count > PLANTS_MAX

      errors.add(:sections, :invalid) unless sections.all? { |section| section["plants"].all? { |plant| valid_plant?(plant) } }
    end

    def valid_plant?(plant)
      plant["name"].present? && STATUSES.include?(plant["status"]) && !plant["quantity"]&.negative? &&
        plant.values.grep(String).all? { |value| value.length <= TEXT_MAX }
    end
  end
end
