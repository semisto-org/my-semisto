class CreateBookmarks < ActiveRecord::Migration[8.1]
  def change
    create_table :bookmarks do |t|
      t.references :bookmarkable, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end
    add_index :bookmarks, [ :bookmarkable_type, :bookmarkable_id, :user_id ], unique: true, name: "idx_bookmarks_unique"
  end
end
