# « Faire relire » (Michael, 2026-12-24): an email waits for a colleague to read
# it before it leaves. An answer belongs to its conversation; a new email, which
# has none yet, to the mailbox it will leave from, and holds its own comments.
class CreateMailReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_reviews do |t|
      t.references :mail_conversation, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :mailbox, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :reviewer, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :status, null: false, default: "asked"
      # One more each time the text changes hands.
      t.integer :turn, null: false, default: 1
      t.text :note
      t.jsonb :to_people, null: false, default: []
      t.jsonb :cc_people, null: false, default: []
      t.string :subject
      t.text :body_text, null: false
      # The email as it was when the review was asked, to show what changed.
      t.jsonb :before
      t.timestamps
      t.check_constraint "num_nonnulls(mail_conversation_id, mailbox_id) = 1", name: "mail_reviews_one_place"
    end

    add_reference :mail_deliveries, :mail_review, foreign_key: { on_delete: :nullify }
    add_reference :notifications, :mail_review, foreign_key: { on_delete: :cascade }
    add_reference :mail_comments, :mail_review, foreign_key: { on_delete: :cascade }
    change_column_null :mail_comments, :mail_conversation_id, true
    add_check_constraint :mail_comments, "num_nonnulls(mail_conversation_id, mail_review_id) = 1", name: "mail_comments_one_place"
  end
end
