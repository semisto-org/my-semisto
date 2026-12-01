# ISC-197 — "Shhh…" global silence: when set, the calm notify pipeline skips this
# user entirely (no new pushed notifications) until they un-silence. Reuses the
# existing Mute model for per-person muting; this column holds the global state.
class AddNotificationsSilencedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :notifications_silenced_at, :datetime
  end
end
