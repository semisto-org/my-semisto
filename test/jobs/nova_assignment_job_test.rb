require "test_helper"

# ISC-616 — assigner Nova, c'est lui confier le travail : le déclencheur vit
# sur la jointure (Assigning — tous les chemins d'assignation la traversent),
# avec les mêmes silences que la notification (mécanique sans assigneur,
# occurrence de série, IA assignant une IA).
class NovaAssignmentJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Design Labs", kind: "design", creator: @user)
    @project.project_memberships.find_or_create_by!(user: User.nova)
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Liste")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: list,
                               recordable: Todo.new, title: "Conditions générales de vente")
  end

  teardown { Current.user = nil }

  test "assigner Nova à une tâche enfile le job" do
    Current.user = @user
    assert_enqueued_with(job: NovaAssignmentJob, args: [ @todo.id, @user.id ]) do
      @todo.recordable.assignee_ids = [ User.nova.id ]
    end
  end

  test "une assignation mécanique (sans assigneur) reste silencieuse" do
    Current.user = nil
    assert_no_enqueued_jobs(only: NovaAssignmentJob) do
      TodoAssignment.create!(todo: @todo.recordable, user: User.nova)
    end
  end

  test "assigner un humain ne convoque personne" do
    Current.user = @user
    assert_no_enqueued_jobs(only: NovaAssignmentJob) do
      @todo.recordable.assignee_ids = [ users(:two).id ]
    end
  end

  test "le job fait répondre Nova en commentaire sur la tâche" do
    assert_difference -> { @todo.comments.where(creator_id: User.nova.id).count }, 1 do
      NovaAssignmentJob.perform_now(@todo.id, @user.id)
    end
  end
end
