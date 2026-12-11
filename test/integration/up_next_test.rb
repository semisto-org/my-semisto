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
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  test "la flèche met une tâche dans « À suivre », un second clic l'en retire" do
    tache = tache("Commander les greffons")

    patch toggle_up_next_path(tache)
    assert UpNextItem.exists?(user: @user, recording: tache)

    patch toggle_up_next_path(tache)
    assert_not UpNextItem.exists?(user: @user, recording: tache)
  end

  test "« À suivre » garde l'ordre dans lequel on a choisi" do
    a = tache("Première")
    b = tache("Deuxième")
    c = tache("Troisième")

    [ c, a, b ].each { |t| patch toggle_up_next_path(t) }

    assert_equal [ "Troisième", "Première", "Deuxième" ],
                 UpNextItem.recordings_for(@user, @hub).map(&:title),
                 "l'ordre EST le sens de cette liste"
  end

  # Une tâche « à suivre » ne doit pas apparaître deux fois : une fois dans la
  # liste choisie, une fois dans les groupes projet → liste (#784).
  test "une tâche à suivre quitte les groupes ordinaires" do
    tache = tache("Commander les greffons", due_on: Date.current)
    patch toggle_up_next_path(tache)

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-item]", 1
    assert_select "[data-testid=my-task]", 0, "elle ne doit pas figurer deux fois"
  end

  test "l'état vide explique le geste au lieu de constater le vide" do
    tache("Une tâche")

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-blank]", 1
    assert_match "↑", response.body
  end

  # « Up Next items also appear in your My Tasks tray » — devenue la POPUP (#784) :
  # « À suivre » y est en tête, comme sur la page.
  test "la popup montre « À suivre » en premier, et l'y distingue" do
    ancienne = tache("Ancienne", due_on: Date.current - 3)
    choisie = tache("Choisie", due_on: Date.current + 30)
    patch toggle_up_next_path(choisie)

    get my_tasks_popup_path
    assert_response :success

    corps = response.body
    assert corps.index("Choisie") < corps.index("Ancienne"),
      "la tâche choisie passe devant celle qui est due depuis trois jours"
    assert_select "[data-testid=up-next-item]", 1
    assert_select "[data-testid=up-next-remove]", 1,
      "sans marque, la popup ne dit plus lesquelles on a choisies"
  end

  # Le bornage : la liste ne survit pas à la perte d'accès. Une tâche d'un projet
  # qu'on quitte ne doit pas rester affichée.
  test "une tâche devenue invisible disparaît de la liste" do
    ferme = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    todoset = ferme.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    liste = Recording.compose!(bucket: ferme, creator: users(:two), parent: todoset,
                               recordable: Todolist.new, title: "Privé")
    secrete = Recording.compose!(bucket: ferme, creator: users(:two), parent: liste,
                                 recordable: Todo.new, title: "Secrète")
    UpNextItem.create!(user: @user, recording: secrete, position: 0)
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    assert_empty UpNextItem.recordings_for(@user, @hub),
      "la liste est bornée par `visible_to`, pas par ce qu'on y a mis un jour"
  end

  test "on ne met pas dans sa liste ce qu'on ne voit pas" do
    ferme = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    todoset = ferme.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    secrete = Recording.compose!(bucket: ferme, creator: users(:two), parent: todoset,
                                 recordable: Todolist.new, title: "Privée")
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    patch toggle_up_next_path(secrete)
    assert_response :not_found
    assert_not UpNextItem.exists?(user: @user, recording: secrete)
  end

  # Michael, 2026-10-08 : « lorsque je veux cocher une todo prioritaire, ça ne
  # se coche pas ». Elle se terminait bien, mais « À suivre » ne filtrait pas les
  # terminées : la ligne revenait en place, case vide, et n'apparaissait pas non
  # plus parmi les terminées dépliées.
  test "cocher une tâche prioritaire la sort de « À suivre », depuis la popup comme depuis la page" do
    tache = tache("Tailler les pommiers")
    patch toggle_up_next_path(tache)

    patch todo_path(tache), headers: { "Turbo-Frame" => "my-tasks-popup-content" }
    assert tache.recordable.reload.completed?
    assert_redirected_to my_tasks_popup_path

    follow_redirect!
    assert_select "[data-testid=up-next-item]", 0, "cochée, elle ne revient pas case vide"

    get my_tasks_path(ancienne: 1, completed: "1")
    assert_select "[data-testid=up-next-item]", 0
    assert_select "[data-testid=my-task-completed]", 1, "elle rejoint les terminées"

    patch todo_path(tache)
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=up-next-item]", 1, "rouverte, elle retrouve sa place"
  end

  # Deux personnes, deux listes.
  test "la liste est personnelle" do
    tache = tache("Partagée")
    UpNextItem.create!(user: users(:two), recording: tache, position: 0)

    assert_empty UpNextItem.recordings_for(@user, @hub)
    assert_equal [ tache.id ], UpNextItem.where(user: users(:two)).pluck(:recording_id)
  end

  private

  def tache(titre, due_on: nil)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: @liste,
                                   recordable: Todo.new(due_on: due_on), title: titre)
    recording.recordable.assignees << @user
    recording
  end
end
