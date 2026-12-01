# ISC-803/804 — les propositions de Nova sur le catalogue : une valeur sourcée
# par champ, en attente d'un contributeur qui l'accepte ou la refuse. Rien ne
# s'écrit jamais directement dans la fiche (esprit recording).
class CreatePlantSuggestions < ActiveRecord::Migration[8.1]
  def change
    create_table :plant_suggestions do |t|
      t.string :target_type, null: false
      t.bigint :target_id, null: false
      t.string :field, null: false
      # jsonb : la valeur garde son type JSON (nombre, tableau, chaîne) — c'est
      # ce qui permet de l'écrire telle quelle dans la colonne visée à l'acceptation.
      t.jsonb :value, null: false
      t.text :source
      t.string :status, null: false, default: "pending"
      t.references :proposed_by, foreign_key: { to_table: :users }
      t.references :reviewed_by, foreign_key: { to_table: :users }
      t.datetime :reviewed_at
      t.timestamps
    end
    add_index :plant_suggestions, [ :target_type, :target_id, :status ]
    # Une seule proposition EN ATTENTE par champ et par fiche — Nova relancée ne
    # doit pas empiler des doublons à dépouiller.
    add_index :plant_suggestions, [ :target_type, :target_id, :field ],
              unique: true, where: "status = 'pending'", name: "index_plant_suggestions_pending_unique"
    add_check_constraint :plant_suggestions, "status IN ('pending','accepted','rejected')",
                         name: "plant_suggestions_status_check"
  end
end
