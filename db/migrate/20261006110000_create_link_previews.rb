# Aperçus riches des liens de la Messagerie (#1445) : une carte par URL, mise en
# cache et partagée par tous les messages qui la citent ; chaque ligne de salon
# et chaque message direct pointe la sienne, et l'auteur peut la masquer.
class CreateLinkPreviews < ActiveRecord::Migration[8.1]
  def change
    create_table :link_previews do |t|
      t.text :url, null: false
      t.string :url_digest, null: false
      t.string :status, null: false, default: "pending"
      t.string :site_name
      t.string :title
      t.text :description
      t.datetime :fetched_at
      t.timestamps
    end
    add_index :link_previews, :url_digest, unique: true

    %i[campfire_lines ping_messages].each do |table|
      add_reference table, :link_preview, foreign_key: { on_delete: :nullify }
      add_column table, :link_preview_masque, :boolean, null: false, default: false
    end
  end
end
