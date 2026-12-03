# C0 (v2 access model): each hub membership carries a projects level.
#
#   "all" (« Tous les projets »): reads every project of the hub, read-only
#         where they are not a member. This is TODAY's behaviour for everyone
#         (`Project.readable_in_hub` opens the hub to any member).
#   "own" (« Ses projets »): reads only the projects they can write
#         (`Project.accessible_to`: member, all_access, or hub admin).
#
# The column default is "all", so every existing membership keeps exactly what
# it reads today, and a new membership keeps today's behaviour until the invite
# screen lets an admin choose. The check constraint keeps any other value out.
class AddProjectsAccessToMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :projects_access, :string, default: "all", null: false
    add_check_constraint :memberships, "projects_access IN ('own', 'all')", name: "memberships_projects_access_check"
  end
end
