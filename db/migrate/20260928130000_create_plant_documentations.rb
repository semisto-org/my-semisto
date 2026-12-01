# ISC-1491→1504 — « Demander à Nova de documenter » passe sur preuves : le code
# lit des sources (PFAF, Wikipédia, les références de la fiche), Jev juge, et
# chaque proposition garde la trace de ce qui la justifie.
class CreatePlantDocumentations < ActiveRecord::Migration[8.1]
  def change
    # Un lot : une demande qui couvre plusieurs fiches (un critère muet, un genre,
    # une sélection du tableur). Sa progression se lit sur ses documentations.
    create_table :plant_documentation_batches do |t|
      t.references :requested_by, foreign_key: { to_table: :users }
      t.string :scope_kind, null: false
      t.string :scope_label, null: false, default: ""
      t.integer :total, null: false, default: 0
      t.timestamps
    end

    # Une documentation : le passage de Nova sur UNE fiche — sources consultées,
    # état, erreur lisible. La fiche affiche la dernière, en direct.
    create_table :plant_documentations do |t|
      t.references :species, null: false, foreign_key: { to_table: :plant_species }
      t.references :batch, foreign_key: { to_table: :plant_documentation_batches }
      t.references :requested_by, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "queued"
      t.jsonb :sources, null: false, default: []
      t.integer :suggestions_count, null: false, default: 0
      t.text :error
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
      t.check_constraint "status IN ('queued','running','done','failed')", name: "plant_documentations_status_check"
    end
    add_index :plant_documentations, %i[species_id created_at]
    add_index :plant_documentations, :species_id, unique: true, where: "status IN ('queued','running')",
                                                  name: "index_plant_documentations_one_in_flight"

    change_table :plant_suggestions do |t|
      t.decimal :confidence, precision: 4, scale: 3
      t.string :source_url
      t.text :excerpt
      t.string :kind, null: false, default: "fill"
      t.jsonb :previous_value
      # Les sources qui disaient AUTRE CHOSE : la relecture voit la contradiction.
      t.jsonb :alternatives, null: false, default: []
      t.references :documentation, foreign_key: { to_table: :plant_documentations, on_delete: :nullify }
    end
    add_check_constraint :plant_suggestions, "kind IN ('fill','correction')", name: "plant_suggestions_kind_check"
  end
end
