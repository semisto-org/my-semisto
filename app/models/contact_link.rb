# Lien simple personne ↔ organisation (deux Contacts du MÊME hub). Pas de champ
# rôle/fonction (décision ISA 2026-06-21). Isolation : les deux contacts d'un même hub.
class ContactLink < ApplicationRecord
  belongs_to :person, class_name: "Contact", foreign_key: :person_contact_id
  belongs_to :organisation, class_name: "Contact", foreign_key: :organisation_contact_id

  validates :organisation_contact_id, uniqueness: { scope: :person_contact_id }
  validate :same_hub

  private

  def same_hub
    return if person && organisation && person.hub_id == organisation.hub_id
    errors.add(:base, "les deux contacts doivent appartenir au même hub")
  end
end
