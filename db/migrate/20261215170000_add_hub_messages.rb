# frozen_string_literal: true

# « Messages » du collectif, la troisième section hors projet après la
# Bibliothèque et les Tâches : un tableau de messages posé dans le seau
# `Library` du hub, ouvert à tous les membres actifs.
#
#   · `libraries.message_board_recording_id` : le tableau de la section ;
#   · `message_categories.bucket_type` : le référentiel de catégories vivait
#     sur un projet (`bucket_id` → projects) ; il peut maintenant vivre aussi
#     sur la Bibliothèque. Les lignes existantes restent des catégories de projet ;
#   · `message_group_grants` : un message de la section restreint à un ou
#     plusieurs groupes. Zéro ligne = tous les membres actifs.
class AddHubMessages < ActiveRecord::Migration[8.1]
  def change
    add_reference :libraries, :message_board_recording, foreign_key: { to_table: :recordings, on_delete: :nullify }, null: true, index: true

    add_column :message_categories, :bucket_type, :string, null: false, default: "Project"
    remove_foreign_key :message_categories, :projects, column: :bucket_id
    remove_index :message_categories, %i[bucket_id name], name: "index_message_categories_on_bucket_id_and_name", unique: true
    add_index :message_categories, %i[bucket_type bucket_id name], unique: true, name: "index_message_categories_on_bucket_and_name"

    create_table :message_group_grants do |t|
      t.references :recording, null: false, foreign_key: { on_delete: :cascade }
      t.references :group, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :message_group_grants, %i[recording_id group_id], unique: true, name: "index_message_group_grants_uniqueness"
  end
end
