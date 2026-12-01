# 2026-10-23 — les LECTURES d'un carnet : une ligne chaque fois qu'un membre
# ouvre la liseuse. Les admins y lisent combien de fois et par combien de
# membres un carnet a été lu.
class CreateCarnetReads < ActiveRecord::Migration[8.1]
  def change
    create_table :carnet_reads do |t|
      t.references :carnet, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
    add_index :carnet_reads, %i[carnet_id member_id]
  end
end
