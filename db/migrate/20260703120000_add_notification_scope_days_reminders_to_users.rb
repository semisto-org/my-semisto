class AddNotificationScopeDaysRemindersToUsers < ActiveRecord::Migration[8.1]
  # #132 (Basecamp art. 1177) — les 3 blockers Gate 2 des réglages de notifications :
  #   - portée globale (radio) : « tout » vs « seulement pings & @mentions »
  #   - jours travaillés des heures calmes (push différé hors jours cochés)
  #   - rappels d'événements / d'échéances (cases dédiées)
  #
  # Défauts non régressifs : portée « all », tous les jours travaillés, rappels ON.
  def change
    add_column :users, :notification_scope, :string, null: false, default: "all"
    add_column :users, :quiet_hours_days, :jsonb, null: false, default: [ 0, 1, 2, 3, 4, 5, 6 ]
    add_column :users, :event_reminders, :boolean, null: false, default: true
    add_column :users, :deadline_reminders, :boolean, null: false, default: true
  end
end
