# frozen_string_literal: true

# Bibliothèque du collectif — seau de spine hors projet.
#
# Un Recording peut désormais vivre dans un Project OU dans une Library. La
# colonne `bucket_type` distingue les deux ; la FK Postgres vers `projects` est
# retirée (une FK ne peut pas viser deux tables). Les lignes existantes sont
# toutes des projets.
class CreateLibrariesAndPolymorphicRecordingBuckets < ActiveRecord::Migration[8.1]
  def up
    create_table :libraries do |t|
      t.references :hub, null: false, foreign_key: true, index: { unique: true }
      t.bigint :root_recording_id
      t.timestamps
    end
    add_foreign_key :libraries, :recordings, column: :root_recording_id, on_delete: :nullify

    create_table :vault_group_grants do |t|
      t.references :recording, null: false, foreign_key: true
      t.references :group, null: false, foreign_key: true
      t.timestamps
    end
    add_index :vault_group_grants, [ :recording_id, :group_id ], unique: true, name: "index_vault_group_grants_uniqueness"

    add_column :recordings, :bucket_type, :string
    # Existing rows are project-bucketed. NOT NULL after backfill.
    execute "UPDATE recordings SET bucket_type = 'Project' WHERE bucket_type IS NULL"
    change_column_null :recordings, :bucket_type, false

    remove_foreign_key :recordings, :projects, column: :bucket_id
    remove_index :recordings, :bucket_id
    remove_index :recordings, name: "index_recordings_on_bucket_id_and_status"
    remove_index :recordings, name: "index_recordings_on_bucket_and_spotlighted_at"

    add_index :recordings, [ :bucket_type, :bucket_id ], name: "index_recordings_on_bucket"
    add_index :recordings, [ :bucket_type, :bucket_id, :status ], name: "index_recordings_on_bucket_and_status"
    add_index :recordings, [ :bucket_type, :bucket_id, :spotlighted_at ],
              name: "index_recordings_on_bucket_and_spotlighted_at",
              where: "(spotlighted_at IS NOT NULL)"
  end

  def down
    remove_index :recordings, name: "index_recordings_on_bucket_and_spotlighted_at"
    remove_index :recordings, name: "index_recordings_on_bucket_and_status"
    remove_index :recordings, name: "index_recordings_on_bucket"

    add_index :recordings, :bucket_id
    add_index :recordings, [ :bucket_id, :status ], name: "index_recordings_on_bucket_id_and_status"
    add_index :recordings, [ :bucket_id, :spotlighted_at ],
              name: "index_recordings_on_bucket_and_spotlighted_at",
              where: "(spotlighted_at IS NOT NULL)"
    add_foreign_key :recordings, :projects, column: :bucket_id

    remove_column :recordings, :bucket_type

    drop_table :vault_group_grants
    remove_foreign_key :libraries, column: :root_recording_id if foreign_key_exists?(:libraries, column: :root_recording_id)
    drop_table :libraries
  end
end
