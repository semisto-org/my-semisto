class CreatePublicLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :public_links do |t|
      t.string :token, null: false
      t.references :recording, null: false, foreign_key: true
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.boolean :include_comments, null: false, default: false
      t.boolean :active, null: false, default: true

      t.timestamps
    end

    add_index :public_links, :token, unique: true
  end
end
