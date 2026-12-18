# Les slides d'un point de l'ordre du jour (Michael, 2026-12-17, vue réunion
# en cours) : un PDF ou des images joints au point, affichés pendant la
# réunion et PARTAGÉS en direct. La slide courante vit ici, pas dans le
# navigateur de quelqu'un : chacun peut avancer depuis son ordinateur, l'écran
# projeté suit. `projector` dit qui a ouvert l'écran projeté.
class CreateAgendaSlideDecks < ActiveRecord::Migration[8.1]
  def change
    create_table :agenda_slide_decks do |t|
      t.references :agenda_item, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :uploaded_by, null: false, foreign_key: { to_table: :users }
      t.references :moved_by, foreign_key: { to_table: :users }
      t.references :projector, foreign_key: { to_table: :users }
      t.integer :page_count, null: false, default: 0
      t.integer :current_index, null: false, default: 0
      t.timestamps
    end
  end
end
