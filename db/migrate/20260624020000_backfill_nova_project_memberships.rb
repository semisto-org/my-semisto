class BackfillNovaProjectMemberships < ActiveRecord::Migration[8.1]
  # ISC-83 — Nova is now auto-added to every project at creation; backfill the
  # projects that already existed so she's a member there too. Idempotent.
  def up
    nova = User.find_by(email_address: "nova@terranova.semisto.org")
    return unless nova

    say_with_time "Adding Nova to existing projects" do
      Project.find_each do |project|
        ProjectMembership.find_or_create_by!(project_id: project.id, user_id: nova.id)
      end
    end
  end

  def down
    nova = User.find_by(email_address: "nova@terranova.semisto.org")
    ProjectMembership.where(user_id: nova.id).delete_all if nova
  end
end
