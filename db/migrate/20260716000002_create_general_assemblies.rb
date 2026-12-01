# Epic #355 (P5) — Assemblées Générales du hub : date, titre, notes, documents
# (convocation, PV, comptes…) via ActiveStorage. Patron référentiel hub-scopé.
class CreateGeneralAssemblies < ActiveRecord::Migration[8.1]
  def change
    create_table :general_assemblies do |t|
      t.references :hub, null: false, foreign_key: true
      t.date :held_on, null: false
      t.string :title
      t.text :notes
      t.timestamps
    end
    add_index :general_assemblies, [ :hub_id, :held_on ]
  end
end
