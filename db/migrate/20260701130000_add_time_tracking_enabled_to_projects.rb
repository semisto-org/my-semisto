class AddTimeTrackingEnabledToProjects < ActiveRecord::Migration[8.1]
  # #112 (Basecamp art. 1163) — time tracking is enabled per project. Default false
  # to match Basecamp's "turn it on" behaviour: a project logs time only once an
  # admin activates it (documented choice; existing projects must be re-enabled).
  def change
    add_column :projects, :time_tracking_enabled, :boolean, null: false, default: false
  end
end
