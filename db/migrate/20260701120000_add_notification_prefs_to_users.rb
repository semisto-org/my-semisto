class AddNotificationPrefsToUsers < ActiveRecord::Migration[8.1]
  # #108 (Basecamp art. 1177 "Work Can Wait") — per-user notification preferences.
  # Quoi : muted_notification_kinds holds the kinds the user turned OFF (opt-out;
  # empty = notify about everything, so existing users keep today's behaviour).
  # Comment : web_push_enabled gates the browser push (in-app is always created).
  # Quand : quiet_hours_* suspend push inside the user's local quiet window.
  def change
    change_table :users, bulk: true do |t|
      t.jsonb   :muted_notification_kinds, null: false, default: []
      t.boolean :web_push_enabled,         null: false, default: true
      t.boolean :quiet_hours_enabled,      null: false, default: false
      t.time    :quiet_hours_start,        null: false, default: "22:00"
      t.time    :quiet_hours_end,          null: false, default: "07:00"
    end
  end
end
