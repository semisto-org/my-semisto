# The Mail space, lot 1 (Michael, 2026-12-23): shared Google Workspace mailboxes,
# connected from the hub settings, copied from Gmail and kept in sync.
#
# These tables live OUTSIDE the Recording spine, like the direct messages: a
# recording is readable by every active member of the hub and feeds search,
# activity and « Tout ». An email is read through the Mail lens only.
#
# Foreign keys cascade in the database: removing a mailbox removes tens of
# thousands of rows in one statement.
#
# Renumbered from 20261223210000, taken the same minute by the Messagerie
# favourites; `if_not_exists` for a database that ran it under that number.
class CreateMailSpace < ActiveRecord::Migration[8.1]
  def change
    create_table :mailboxes, if_not_exists: true do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :connected_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :email_address, null: false
      t.string :name, null: false
      t.string :color, null: false
      t.string :status, null: false, default: "pending"
      t.integer :position, null: false, default: 0
      # Encrypted (Mailboxes::Vault), never rendered.
      t.text :encrypted_refresh_token
      # Where Gmail's change log was read up to.
      t.string :history_id
      t.datetime :synced_at
      t.string :last_error
      # The import of the whole history, newest first, page by page.
      t.string :import_page_token
      t.datetime :import_started_at
      t.datetime :import_touched_at
      t.datetime :import_finished_at
      t.integer :import_total
      t.integer :import_count, null: false, default: 0
      t.timestamps
    end
    # One mailbox belongs to one hub only.
    add_index :mailboxes, :email_address, unique: true, if_not_exists: true

    create_table :mail_conversations, if_not_exists: true do |t|
      t.references :mailbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :gmail_thread_id, null: false
      t.string :subject
      t.text :snippet
      # The person outside we are talking with.
      t.string :correspondent_name
      t.string :correspondent_email
      t.string :status, null: false, default: "to_handle"
      t.date :waiting_until
      t.references :assignee, foreign_key: { to_table: :users, on_delete: :nullify }
      t.integer :messages_count, null: false, default: 0
      t.boolean :has_attachments, null: false, default: false
      # Gmail's side: still in the inbox, or gone to trash or spam.
      t.boolean :in_inbox, null: false, default: false
      t.boolean :hidden, null: false, default: false
      t.datetime :last_message_at
      t.datetime :last_inbound_at
      t.datetime :last_outbound_at
      t.timestamps
    end
    add_index :mail_conversations, %i[mailbox_id gmail_thread_id], unique: true, if_not_exists: true
    add_index :mail_conversations, %i[mailbox_id status last_message_at], if_not_exists: true
    add_index :mail_conversations, %i[mailbox_id last_outbound_at], if_not_exists: true

    create_table :mail_messages, if_not_exists: true do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :mailbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      # The colleague who sent it from My Semisto; nil when it left from Gmail.
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :gmail_id, null: false
      # RFC 5322 identifiers, what makes a reply land in the right thread.
      t.string :message_id_header
      t.text :references_header
      t.string :list_id
      t.string :from_name
      t.string :from_email
      t.string :reply_to_email
      t.jsonb :to_people, null: false, default: []
      t.jsonb :cc_people, null: false, default: []
      t.string :subject
      t.text :body_text
      t.text :body_html
      t.boolean :outgoing, null: false, default: false
      t.boolean :hidden, null: false, default: false
      t.datetime :sent_at, null: false
      t.tsvector :search_vector
      t.timestamps
    end
    add_index :mail_messages, %i[mailbox_id gmail_id], unique: true, if_not_exists: true
    add_index :mail_messages, %i[mail_conversation_id sent_at], if_not_exists: true
    add_index :mail_messages, :search_vector, using: :gin, if_not_exists: true

    # The file itself stays in Gmail and is fetched when someone opens it.
    create_table :mail_attachments, if_not_exists: true do |t|
      t.references :mail_message, null: false, foreign_key: { on_delete: :cascade }
      t.string :part_id, null: false
      t.string :filename, null: false
      t.string :content_type
      t.bigint :byte_size, null: false, default: 0
      t.string :content_id
      t.boolean :inline, null: false, default: false
      t.timestamps
    end
  end
end
