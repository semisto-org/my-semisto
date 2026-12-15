# Retrait du Terranova Builder (2026-12-15), seconde étape : la purge a été
# jouée en production (`builder:remove_product_hub`), les tables et ce qui
# parlait encore du Builder dans le schéma partent.
#
# Même numéro dans my-semisto : la base v2 est une copie de la v1.
class DropBuilderTables < ActiveRecord::Migration[8.1]
  def up
    drop_table :builder_votes, if_exists: true
    drop_table :builder_request_tags, if_exists: true
    drop_table :builder_requests, if_exists: true
    remove_column :users, :builder_news_seen_at, if_exists: true
    remove_index :projects, name: "index_projects_single_builder", if_exists: true

    remove_check_constraint :interface_grants, name: "interface_grants_hub_presence", if_exists: true
    add_check_constraint :interface_grants,
                         "(interface::text = 'planto'::text) AND hub_id IS NULL OR (interface::text <> 'planto'::text) AND hub_id IS NOT NULL",
                         name: "interface_grants_hub_presence"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
