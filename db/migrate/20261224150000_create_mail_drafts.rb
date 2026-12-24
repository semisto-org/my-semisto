# Drafts someone finds in the Mail space (Michael, 2026-12-24): « je demande à
# Claude d'écrire un email via le connecteur, je dois pouvoir le relire, le
# modifier, l'envoyer ou le supprimer ». Claude leaves them through the API, or
# in Gmail, whose own drafts are followed. An answer belongs to its conversation,
# a new email to the mailbox it will leave from.
class CreateMailDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_drafts do |t|
      t.references :mail_conversation, foreign_key: { on_delete: :cascade }
      t.references :mailbox, foreign_key: { on_delete: :cascade }
      # Whom Claude wrote it for; nobody is known of a draft that comes from Gmail.
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :source, null: false
      # One more each time the text changes, wherever it does.
      t.integer :version, null: false, default: 1
      t.jsonb :to_people, null: false, default: []
      t.jsonb :cc_people, null: false, default: []
      t.string :subject
      t.text :body_text, null: false, default: ""
      # Its twin in Gmail, the email it holds there and the version it was written in.
      t.references :gmail_mailbox, foreign_key: { to_table: :mailboxes, on_delete: :cascade }, index: false
      t.string :gmail_draft_id
      t.string :gmail_message_id
      t.integer :gmail_version
      # Why it can only be finished in Gmail: hidden recipients, files too heavy.
      t.string :gmail_only
      t.datetime :discarded_at
      t.timestamps
      t.index %i[gmail_mailbox_id gmail_draft_id], unique: true
      t.check_constraint "num_nonnulls(mail_conversation_id, mailbox_id) = 1", name: "mail_drafts_one_place"
    end

    add_reference :mail_deliveries, :mail_draft, foreign_key: { on_delete: :nullify }
    add_column :mailboxes, :drafts_synced_at, :datetime
  end
end
