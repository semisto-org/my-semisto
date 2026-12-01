# 2026-10-23 — LES CARNETS. Des documents PDF écrits par des membres de Semisto
# (un ou plusieurs auteurs), que les admins du hub déposent et mettent en ligne ;
# tous les membres de l'association les téléchargent depuis My Semisto.
class CreateCarnets < ActiveRecord::Migration[8.1]
  def change
    create_table :carnets do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :title, null: false
      t.text :description, null: false, default: ""
      # En ligne depuis… ; vide = brouillon, invisible des membres.
      t.datetime :published_at
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :carnets, %i[hub_id published_at]

    # Les auteurs, dans l'ordre où ils signent.
    create_table :carnet_authors do |t|
      t.references :carnet, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :carnet_authors, %i[carnet_id member_id], unique: true
  end
end
