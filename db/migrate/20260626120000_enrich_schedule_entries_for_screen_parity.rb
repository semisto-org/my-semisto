# Enriches ScheduleEntry for the project Schedule screen parity (ISC-161→172).
#
#   circled            — "Circle event" affordance (art. 1120): highlights the
#                        event with a ring in the month grid.
#   series_id          — self-referential pointer to the parent/series record
#                        (🔄). NULL on standalone events and on the series parent
#                        itself; set on generated instances (🗓️). Mirrors the
#                        Basecamp recurring-to-do parent/instance model (ISC-171,
#                        Reference/Basecamp/03-…md §2.3/§2.8).
#   recurrence_role    — "standalone" | "series" | "instance".
#   recurrence_until   — optional end date for the series (NULL = open-ended).
#   recurrence_config  — jsonb holding custom Weekly/Monthly options (ISC-165).
class EnrichScheduleEntriesForScreenParity < ActiveRecord::Migration[8.1]
  def change
    change_table :schedule_entries, bulk: true do |t|
      t.boolean :circled, default: false, null: false
      t.bigint :series_id
      t.string :recurrence_role, default: "standalone", null: false
      t.date :recurrence_until
      t.jsonb :recurrence_config, default: {}, null: false
    end

    add_index :schedule_entries, :series_id
    add_index :schedule_entries, :recurrence_role
  end
end
