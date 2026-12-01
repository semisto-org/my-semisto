# Le Playbook de Semisto (2026-10-24) — chapitres et pages, deux recordables de
# la spine rangés dans le QG du hub (comme les Contacts). Commentaires,
# abonnements, activité et corbeille sont hérités ; ces tables ne portent que
# ce qui est propre au Playbook.
class CreatePlaybook < ActiveRecord::Migration[8.1]
  def change
    create_table :playbook_chapters do |t|
      t.integer :position, null: false, default: 0
      t.string :notion_id
      t.timestamps
    end

    create_table :playbook_pages do |t|
      t.integer :position, null: false, default: 0
      t.string :status, null: false, default: "draft"
      t.boolean :key_page, null: false, default: false
      t.date :review_on
      t.date :review_reminded_on
      t.string :notion_id
      t.timestamps
    end

    create_table :playbook_page_authors do |t|
      t.references :playbook_page, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.timestamps
      t.index %i[playbook_page_id user_id], unique: true
    end

    create_table :playbook_chapter_coauthors do |t|
      t.references :playbook_chapter, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :granted_by, foreign_key: { to_table: :users }
      t.timestamps
      t.index %i[playbook_chapter_id user_id], unique: true
    end

    create_table :playbook_page_versions do |t|
      t.references :playbook_page, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.string :title
      t.text :body
      t.datetime :created_at, null: false
    end

    create_table :playbook_reads do |t|
      t.references :playbook_page, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.datetime :created_at, null: false
      t.index %i[playbook_page_id user_id], unique: true
    end
  end
end
