class AddTimeFormatToUsers < ActiveRecord::Migration[8.1]
  # #26 — Account & Settings. A persistent display preference applied at render
  # time (Basecamp art. 1157 "Preferences"). "24h" (default, EU) or "12h" (AM/PM).
  def change
    add_column :users, :time_format, :string, default: "24h", null: false
  end
end
