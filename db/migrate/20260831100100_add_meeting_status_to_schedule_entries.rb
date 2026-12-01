# Phase 12 T1 (ISC-818/D9) — le statut de réunion, 100 % MANUEL : un
# organisateur démarre, un organisateur termine (fin confirmée en modale).
# Deux horodatages nus suffisent — l'état (à venir / en cours / terminée) se
# dérive, et les séparateurs du fil (D15, T3) se dériveront des mêmes valeurs.
class AddMeetingStatusToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :meeting_started_at, :datetime
    add_column :schedule_entries, :meeting_ended_at, :datetime
  end
end
