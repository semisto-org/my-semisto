# Lien simple personne ↔ organisation (deux Contacts du MÊME hub). Isolation : les
# deux contacts d'un même hub. Since the CRM (Michael, 2026-12-24) the link says
# what the person does there (`role`, « Directrice »), which the ISA of 2026-06-21 left out.
class ContactLink < ApplicationRecord
  belongs_to :person, class_name: "Contact", foreign_key: :person_contact_id
  belongs_to :organisation, class_name: "Contact", foreign_key: :organisation_contact_id

  validates :organisation_contact_id, uniqueness: { scope: :person_contact_id }
  validate :same_hub
  normalizes :role, with: ->(value) { value.to_s.squish.presence }
  validates :role, length: { maximum: 120 }

  private

  def same_hub
    return if person && organisation && person.hub_id == organisation.hub_id
    errors.add(:base, "les deux contacts doivent appartenir au même hub")
  end
end
