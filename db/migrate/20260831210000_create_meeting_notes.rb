# T4 Réunions (ISC-812, #997) — la prise de notes PAR PERSONNE d'un événement :
# une ligne par (événement × personne), unique par construction (D7 — jamais de
# co-édition : Lexxy n'en a aucune, chacun écrit SA note et lit celles des
# autres en direct, par remplacements Turbo record-level, D6). Le contenu vit
# dans ActionText (`has_rich_text :body`) — aucune colonne de texte ici.
#
# Annexe hors-spine d'un ScheduleEntry, comme l'ODJ et la présence : une note
# de réunion n'est pas un recordable — elle n'a ni fil, ni corbeille propres,
# elle EST un fragment de la page de l'événement.
class CreateMeetingNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_notes do |t|
      t.references :schedule_entry, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.timestamps
      # L'unicité EST la feature (une note par personne) : l'index la scelle en
      # base, la fusion de comptes (UserMerge) s'y appuie pour dédoublonner.
      t.index [ :schedule_entry_id, :user_id ], unique: true, name: "index_meeting_notes_uniqueness"
    end
  end
end
