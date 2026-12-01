# Michael, 2026-11-27 (suite de #1882) — le rappel J-5 aux ORGANISATEURS
# (`OrganizerReminderJob`, #746) suit le même chemin que l'appel à sujets : un
# choix du type de réunion, éteint par défaut. Un événement sans type n'en
# reçoit plus.
class AddOrganizerReminderEnabledToMeetingTypes < ActiveRecord::Migration[8.1]
  def change
    add_column :meeting_types, :organizer_reminder_enabled, :boolean, default: false, null: false
  end
end
