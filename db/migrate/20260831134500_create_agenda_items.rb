# ISC-811 (T2 Réunions, #997) — l'ordre du jour d'un événement : des POINTS
# portés et minutés, et des PAUSES (D10 : glissables, durée, sans porteur,
# visuellement distinctes). Annexe hors-spine d'un ScheduleEntry, comme les
# participants/organisateurs : l'ODJ n'est pas un recordable — il n'a ni fil,
# ni corbeille, ni recherche propres, il EST la fiche de l'événement.
#
# `owner_id` nullable : un point peut n'avoir pas encore de porteur, et une
# pause n'en a JAMAIS (validation au modèle). `duration_minutes` nullable : un
# point pas encore minuté n'empêche pas l'ODJ d'exister — le total ignore les
# absents. `position` non nul : l'ordre EST l'information (on réordonne au
# glisser), un item sans position n'aurait pas de place.
class CreateAgendaItems < ActiveRecord::Migration[8.1]
  def change
    create_table :agenda_items do |t|
      t.references :schedule_entry, null: false, foreign_key: true, index: false
      t.string :kind, null: false, default: "point"
      t.string :title
      t.references :owner, foreign_key: { to_table: :users }
      t.integer :duration_minutes
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    # L'index composite sert LA lecture de l'ODJ (les items d'un événement, dans
    # l'ordre) ; un index simple sur schedule_entry_id serait son préfixe.
    add_index :agenda_items, [ :schedule_entry_id, :position ]
  end
end
