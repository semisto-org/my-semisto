# C0 (v2 access model): a project membership is "admin" or "member".
#
# Today every project member has the same powers: write the content AND change
# the project's settings (name, access, pole, dates, archive). A "member" keeps
# the content and loses the settings; an "admin" keeps both. So the role that
# preserves today's powers is "admin", for every existing row (the column
# default backfills them), and for new rows until an admin chooses otherwise.
class AddRoleToProjectMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :project_memberships, :role, :string, default: "admin", null: false
    add_check_constraint :project_memberships, "role IN ('admin', 'member')", name: "project_memberships_role_check"
  end
end
