# ISC-270 — soumission d'un avis PAR LE MEMBRE : un seul avis par séance × auteur
# (contact). Index unique PARTIEL (contact_id NOT NULL) : les retours internes
# créés SANS auteur (Academio, contact_id nil) restent libres — seule la soumission
# membre (contact présent) est contrainte → doublon = 409.
class AddUniqueIndexToSessionFeedbacks < ActiveRecord::Migration[8.1]
  def change
    add_index :session_feedbacks, [ :schedule_entry_id, :contact_id ],
              unique: true, where: "contact_id IS NOT NULL",
              name: "index_session_feedbacks_on_session_and_contact"
  end
end
