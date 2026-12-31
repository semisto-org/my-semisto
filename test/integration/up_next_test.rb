require "test_helper"

# « Up Next » — leur zone de priorités sur « My tasks », relevée le 2026-08-02 :
# « Focus on your priorities. Click the arrow ↑ next to a task to move it here.
# Up Next items also appear in your My Tasks tray, at the bottom of your screen. »
#
# C'est une liste CHOISIE, pas un tri. Notre écran groupait par échéance et le
# commentaire du code appelait déjà ça « Up Next » (1178) : deux choses
# différentes sous une même étiquette, et le manque restait invisible.
class UpNextTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  test "la flèche met une tâche dans « À suivre », un second clic l'en retire" do
    task = self.task("Commander les greffons")

    patch toggle_up_next_path(task)
    assert UpNextItem.exists?(user: @user, recording: task)

    patch toggle_up_next_path(task)
    assert_not UpNextItem.exists?(user: @user, recording: task)
  end

  test "« À suivre » garde l'ordre dans lequel on a choisi" do
    a = task("Première")
    b = task("Deuxième")
    c = task("Troisième")

    [ c, a, b ].each { |t| patch toggle_up_next_path(t) }

    assert_equal [ "Troisième", "Première", "Deuxième" ],
                 UpNextItem.recordings_for(@user, @hub).map(&:title),
                 "l'ordre EST le sens de cette liste"
  end

  # Une tâche « à suivre » ne doit pas apparaître deux fois : une fois dans la
  # liste choisie, une fois dans les groupes projet → liste (#784).
  test "une tâche à suivre quitte les groupes ordinaires" do
    task = self.task("Commander les greffons", due_on: Date.current)
    patch toggle_up_next_path(task)

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-item]", 1
    assert_select "[data-testid=my-task]", 0, "elle ne doit pas figurer deux fois"
  end

  test "l'état vide explique le geste au lieu de constater le vide" do
    task("Une tâche")

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-blank]", 1
    assert_match "↑", response.body
  end

  # « Up Next items also appear in your My Tasks tray » — devenue la POPUP (#784) :
  # « À suivre » y est en tête, comme sur la page.
  test "la popup montre « À suivre » en premier, et l'y distingue" do
    former = task("Ancienne", due_on: Date.current - 3)
    chosen = task("Choisie", due_on: Date.current + 30)
    patch toggle_up_next_path(chosen)

    get my_tasks_popup_path
    assert_response :success

    body = response.body
    assert body.index("Choisie") < body.index("Ancienne"),
      "la tâche choisie passe devant celle qui est due depuis trois jours"
    assert_select "[data-testid=up-next-item]", 1
    assert_select "[data-testid=up-next-remove]", 1,
      "sans marque, la popup ne dit plus lesquelles on a choisies"
  end

  # Le bornage : la liste ne survit pas à la perte d'accès. Une tâche d'un projet
  # qu'on quitte ne doit pas rester affichée.
  test "une tâche devenue invisible disparaît de la liste" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    list = Recording.compose!(bucket: closed, creator: users(:two), parent: todoset,
                               recordable: Todolist.new, title: "Privé")
    secret = Recording.compose!(bucket: closed, creator: users(:two), parent: list,
                                 recordable: Todo.new, title: "Secrète")
    UpNextItem.create!(user: @user, recording: secret, position: 0)
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    assert_empty UpNextItem.recordings_for(@user, @hub),
      "la liste est bornée par `visible_to`, pas par ce qu'on y a mis un jour"
  end

  test "on ne met pas dans sa liste ce qu'on ne voit pas" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    secret = Recording.compose!(bucket: closed, creator: users(:two), parent: todoset,
                                 recordable: Todolist.new, title: "Privée")
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    patch toggle_up_next_path(secret)
    assert_response :not_found
    assert_not UpNextItem.exists?(user: @user, recording: secret)
  end

  # Michael, 2026-10-08 : « lorsque je veux cocher une todo prioritaire, ça ne
  # se coche pas ». Elle se terminait bien, mais « À suivre » ne filtrait pas les
  # terminées : la ligne revenait en place, case vide, et n'apparaissait pas non
  # plus parmi les terminées dépliées.
  test "cocher une tâche prioritaire la sort de « À suivre », depuis la popup comme depuis la page" do
    task = self.task("Tailler les pommiers")
    patch toggle_up_next_path(task)

    patch todo_path(task), headers: { "Turbo-Frame" => "my-tasks-popup-content" }
    assert task.recordable.reload.completed?
    assert_redirected_to my_tasks_popup_path

    follow_redirect!
    assert_select "[data-testid=up-next-item]", 0, "cochée, elle ne revient pas case vide"

    get my_tasks_path(ancienne: 1, completed: "1")
    assert_select "[data-testid=up-next-item]", 0
    assert_select "[data-testid=my-task-completed]", 1, "elle rejoint les terminées"

    patch todo_path(task)
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-item]", 1, "rouverte, elle retrouve sa place"
  end

  # Deux personnes, deux listes.
  test "la liste est personnelle" do
    task = self.task("Partagée")
    UpNextItem.create!(user: users(:two), recording: task, position: 0)

    assert_empty UpNextItem.recordings_for(@user, @hub)
    assert_equal [ task.id ], UpNextItem.where(user: users(:two)).pluck(:recording_id)
  end

  private

  def task(title, due_on: nil)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                   recordable: Todo.new(due_on: due_on), title: title)
    recording.recordable.assignees << @user
    recording
  end
end
