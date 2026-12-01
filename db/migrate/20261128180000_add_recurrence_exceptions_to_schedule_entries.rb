# 2026-11-28 — les dates qu'une série ne doit plus jamais reposer.
#
# Une occurrence détachée (« cet événement », annulation, déménagement) ou
# purgée de la corbeille laissait sa date sans occurrence attachée : la passe
# de nuit de `ScheduleExpansionJob` la reposait, et le calendrier montrait la
# réunion deux fois (« Coordination Academy », 2 et 9 décembre). La règle
# retient désormais ces dates.
class AddRecurrenceExceptionsToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :recurrence_exceptions, :date, array: true, default: [], null: false
  end
end
