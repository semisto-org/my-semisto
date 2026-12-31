require "test_helper"

# #792 — « Afficher les listes terminées » (leur « Show completed lists »). Une
# liste 100 % cochée restait à pleine hauteur dans le flux : sur un todoset
# chargé, l'écran se remplit de travail fini.
class TodosetCompletedListsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording

    @in_progress = liste("Printemps")
    tache(@in_progress, "Tailler")
    @finished = liste("Hiver")
    tache(@finished, "Protéger les jeunes plants", completed: true)
  end

  def liste(title)
    Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                       recordable: Todolist.new, title: title)
  end

  def tache(list, title, completed: false)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: list,
                             recordable: Todo.new, title: title)
    rec.recordable.complete!(by: @user) if completed
    rec
  end

  test "une liste toute cochée est absente par défaut, l'active reste" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    assert_select "h2 a", text: "Printemps"
    assert_select "h2 a", text: "Hiver", count: 0
  end

  test "la bascule annonce le compte et fait revenir la liste" do
    get todoset_path(@todoset, ancienne: 1)
    assert_select "[data-testid=completed-lists-toggle]", text: /Afficher la liste terminée/

    get todoset_path(@todoset, completed_lists: "1", ancienne: 1)
    assert_select "h2 a", text: "Hiver"
    assert_select "[data-testid=completed-lists-toggle]", text: /Masquer la liste terminée/
  end

  test "le compte est juste quand plusieurs listes sont terminées" do
    second = liste("Automne")
    tache(second, "Ramasser les feuilles", completed: true)

    get todoset_path(@todoset, ancienne: 1)
    assert_select "[data-testid=completed-lists-toggle]", text: /Afficher les 2 listes terminées/
  end

  # Le critère de persistance : la préférence tient d'une requête à l'autre.
  test "la préférence est retenue par personne et par outil" do
    get todoset_path(@todoset, completed_lists: "1", ancienne: 1)
    get todoset_path(@todoset, ancienne: 1)
    assert_select "h2 a", { text: "Hiver", count: 1 }, "la préférence doit survivre à la requête suivante"

    other_set = @project.install_tool!(kind: "todoset", name: "Autre", creator: @user).root_recording
    finished_elsewhere = Recording.compose!(bucket: @project, creator: @user, parent: other_set,
                                           recordable: Todolist.new, title: "Ailleurs terminée")
    t = Recording.compose!(bucket: @project, creator: @user, parent: finished_elsewhere,
                           recordable: Todo.new, title: "Fini")
    t.recordable.complete!(by: @user)

    get todoset_path(other_set, ancienne: 1)
    assert_select "h2 a", text: "Ailleurs terminée", count: 0,
      message: "le réglage d'un todoset ne décide pas pour un autre"
  end

  # Une liste VIDE n'est pas « terminée » : rien n'y a été fait, et la masquer
  # ferait disparaître celle qu'on vient de créer avant de la remplir.
  test "une liste vide reste visible" do
    empty = liste("Toute neuve")
    get todoset_path(@todoset, ancienne: 1)
    assert_select "h2 a", text: "Toute neuve"
    assert_not_nil empty
  end

  test "sans aucune liste terminée, aucune bascule" do
    @finished.recordable # la liste terminée existe ; on la vide de son achèvement
    Recording.where(parent: @finished).each { |t| t.recordable.reopen! }

    get todoset_path(@todoset, ancienne: 1)
    assert_select "[data-testid=completed-lists-toggle]", count: 0
  end

  # Filtrer, c'est demander ces listes-là explicitement : les masquer répondrait
  # à côté de la question posée.
  test "la recherche l'emporte sur le repli" do
    get todoset_path(@todoset, q: "Hiver", ancienne: 1)
    assert_select "h2 a", text: "Hiver"
    assert_select "[data-testid=completed-lists-toggle]", count: 0
  end
end
