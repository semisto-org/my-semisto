# A contact in a network list, with what they know how to do (among the list's
# know-how) and a short note (« Partenaire depuis 2023 »).
class ContactListEntry < ApplicationRecord
  belongs_to :contact_list
  belongs_to :contact

  normalizes :note, with: ->(v) { v.to_s.squish }
  normalizes :skills, with: ->(v) { Array(v).map { _1.to_s.squish }.reject(&:blank?).uniq }

  validates :contact_id, uniqueness: { scope: :contact_list_id }
  validates :note, length: { maximum: 160 }
  validate :same_hub
  validate :known_skills

  private

  def same_hub
    errors.add(:contact, :invalid) if contact && contact_list && contact.hub_id != contact_list.hub_id
  end

  def known_skills
    errors.add(:skills, :invalid) if contact_list && (skills - contact_list.skills).any?
  end
end
