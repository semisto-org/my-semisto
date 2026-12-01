require "test_helper"
require "rake"

# #248 — la rake task tools:rename_default_titles renomme les titres d'outils
# par défaut anglais vers le canon FR, à l'égalité stricte, sans toucher les
# titres personnalisés, et de façon idempotente.
class RenameDefaultToolTitlesTest < ActiveSupport::TestCase
  setup do
    @project = Project.create!(hub: hubs(:wallonie), name: "Jardin IT", kind: "circle", creator: users(:one))
    Rails.application.load_tasks unless Rake::Task.task_defined?("tools:rename_default_titles")
  end

  def run_task
    task = Rake::Task["tools:rename_default_titles"]
    task.reenable
    capture_io { task.invoke }
  end

  test "renames an exact old English default, never a customised title" do
    default = @project.install_tool!(kind: "message_board", name: "Message Board", creator: users(:one)).root_recording
    custom  = @project.install_tool!(kind: "message_board", name: "Message Board Q3", creator: users(:one)).root_recording

    run_task

    assert_equal "Tableau de messages", default.reload.title
    assert_equal "Message Board Q3", custom.reload.title, "un titre personnalisé n'est jamais touché"
  end

  test "renames Vault and Inbox defaults too, and is idempotent" do
    vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: users(:one)).root_recording
    inbox = @project.install_tool!(kind: "inbox", name: "Email Forwards", creator: users(:one)).root_recording

    run_task
    run_task # idempotent — a second pass changes nothing

    assert_equal "Docs et fichiers", vault.reload.title
    assert_equal "Transferts d'e-mails", inbox.reload.title
  end
end
