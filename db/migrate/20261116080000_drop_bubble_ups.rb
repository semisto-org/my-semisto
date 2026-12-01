# Michael, 2026-11-16 : la fonction « Remonter » (Bubble Up) n'est pas utilisée,
# elle disparaît du code. Sa table part avec elle. Le `down` la recrée vide.
class DropBubbleUps < ActiveRecord::Migration[8.1]
  def change
    drop_table :bubble_ups do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.datetime :surface_at, null: false

      t.timestamps
      t.index [ :user_id, :recording_id ], unique: true
    end
  end
end
