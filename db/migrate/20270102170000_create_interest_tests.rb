# The interest test of an idea (Michael, 2027-01-02): one public question, opened by
# its link, that says when people could come and whether the price suits them, and
# keeps an e-mail to warn them once, if the activity happens.
class CreateInterestTests < ActiveRecord::Migration[8.1]
  def change
    create_table :interest_tests do |t|
      t.references :idea_note, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :token, null: false, index: { unique: true }
      t.string :question, null: false
      t.text :intro, default: "", null: false
      t.jsonb :periods, default: [], null: false
      t.integer :price_cents
      t.datetime :closed_at
      t.timestamps
    end

    create_table :interest_answers do |t|
      t.references :interest_test, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :email, null: false
      t.string :first_name, default: "", null: false
      t.jsonb :periods, default: [], null: false
      t.string :price_answer
      t.text :comment, default: "", null: false
      t.datetime :notified_at
      t.timestamps
      t.index [ :interest_test_id, :email ], unique: true
    end

    add_column :projects, :announce_to_interested, :boolean, default: false, null: false
  end
end
