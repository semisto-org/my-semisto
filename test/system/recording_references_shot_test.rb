require "application_system_test_case"

# #651 — capture pour la PR : la section « Références » sur la page d'une TÂCHE,
# avec la phrase de portée. Écran authentifié : Chrome headless ne sait pas se
# connecter seul, d'où le passage par Capybara.
class RecordingReferencesShotTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set,
                               recordable: Todolist.new, title: "Préparation du terrain")
    @tache = Recording.compose!(bucket: @project, creator: @user, parent: list,
                                recordable: Todo.new, title: "Décompacter la bande nord")

    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    { "Compte rendu du chantier de mars" => "Le décompactage reste à faire",
      "Plan de plantation 2026" => "Dépend du décompactage" }.each do |title, sentence|
      message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                   recordable: Message.new, title: title)
      message.recordable.update!(body: %(<div>#{sentence} — voir <a href="/todos/#{@tache.id}">la tâche</a>.</div>))
    end
  end

  test "la page d'une tâche montre qui la mentionne" do
    sign_in_as @user

    visit todo_path(@tache, ancienne: 1)
    assert_selector "[data-testid=recording-references]"
    assert_text "Compte rendu du chantier de mars"
    assert_text "Plan de plantation 2026"
    assert_selector "[data-testid=recording-references-scope]"
    screenshot_fullpage("651-references")
  end
end
