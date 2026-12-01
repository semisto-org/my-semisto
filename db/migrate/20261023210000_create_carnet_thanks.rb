# 2026-10-23 — « Remercier Patrick » au bas d'un carnet : 0,1 Semos du lecteur
# vers les auteurs, une fois par lecteur et par carnet.
class CreateCarnetThanks < ActiveRecord::Migration[8.1]
  def change
    create_table :carnet_thanks do |t|
      t.references :carnet, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.integer :amount_cents, null: false
      t.datetime :created_at, null: false
    end
    add_index :carnet_thanks, %i[carnet_id member_id], unique: true
  end
end
