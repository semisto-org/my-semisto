class AddHillTrackingToTodolists < ActiveRecord::Migration[8.1]
  def change
    # ISC-135/136/138 — a to-do list is plotted on the Hill Chart only when
    # explicitly "tracked" (••• → Track this on the Hill Chart). Its dot colour
    # is assigned once and stays stable for the list. hill_position already exists.
    add_column :todolists, :tracked_on_hill, :boolean, default: false, null: false
    add_column :todolists, :hill_color, :string
  end
end
