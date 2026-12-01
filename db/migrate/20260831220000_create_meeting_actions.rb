# T5 Réunions (ISC-813/814, #997) — le RELEVÉ D'ACTIONS d'un événement : des
# lignes légères posées EN SÉANCE (« qui fait quoi »), annexe hors-spine d'un
# ScheduleEntry comme l'ODJ et la présence — pas un recordable : une action de
# réunion n'a ni fil, ni corbeille, ni recherche propres ; quand elle mérite
# tout ça, on la PROMEUT en vrai Todo de la spine (D14) et `todo_recording_id`
# garde le lien. Ouvert à TOUS ceux qui ont accès à l'événement (D2) — aucune
# garde organisateurs ici, contrairement à l'ODJ.
#
# `owner_id` nullable : le porteur pressenti peut rester à définir.
# `done_inline_at` : « réglé en séance » — l'action s'est faite pendant la
# réunion, elle ne deviendra jamais un to-do. `created_by_id` distinct du
# porteur (ISC-813 : créateur et porteur lisibles séparément). Le FK du to-do
# né s'efface si le recording disparaît (incinération) : l'action redevient
# promouvable plutôt que de bloquer la suppression.
class CreateMeetingActions < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_actions do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.text :body, null: false
      t.references :owner, foreign_key: { to_table: :users }
      t.datetime :done_inline_at
      t.references :todo_recording, foreign_key: { to_table: :recordings, on_delete: :nullify }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    # L'index composite sert LA lecture du panneau (les actions d'un événement,
    # dans l'ordre) ; un index simple sur schedule_entry_id serait son préfixe.
    add_index :meeting_actions, [ :schedule_entry_id, :position ]
  end
end
