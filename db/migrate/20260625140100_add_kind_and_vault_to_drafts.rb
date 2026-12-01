# ISC-159 — Drafts now cover Docs & Files documents too, not only message-board posts.
# `kind` distinguishes a "message" draft from a "document" draft; a document draft also
# remembers the destination Vault recording so "Post this doc" publishes it back into
# the right Docs & Files screen. Existing drafts are message drafts (backfilled default).
class AddKindAndVaultToDrafts < ActiveRecord::Migration[8.1]
  def change
    add_column :drafts, :kind, :string, null: false, default: "message"
    add_reference :drafts, :vault_recording, foreign_key: { to_table: :recordings }
  end
end
