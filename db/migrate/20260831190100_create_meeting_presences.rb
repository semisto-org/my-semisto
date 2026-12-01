# T3 Réunions (ISC-819/820 — présence en direct + présents réels). Une ligne par
# (événement × personne) : `last_seen_at` porte le battement du canal de
# présence (rond vert = battement frais), `attended_at` mémorise qu'on a été VU
# pendant que la réunion tournait — c'est la trace des « présents réels »,
# affichée après coup et servie à l'API. Une table plutôt qu'un jsonb d'ids :
# la fusion de comptes (UserMerge) sait quoi en faire, et la probe de
# complétude l'exige.
class CreateMeetingPresences < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_presences do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: true
      t.datetime :last_seen_at, null: false
      t.datetime :attended_at
      t.timestamps
      t.index [ :schedule_entry_id, :user_id ], unique: true, name: "index_meeting_presences_uniqueness"
    end
  end
end
