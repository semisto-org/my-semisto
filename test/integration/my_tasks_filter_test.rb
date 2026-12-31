require "test_helper"

# Le champ « Filter… » de leur barre d'onglets sur « My tasks » — présent sur
# les deux onglets. C'est un filtre de VUE : il réduit ce que l'écran montre, il
# ne cherche pas dans le hub (ça, c'est la recherche globale, et confondre les
# deux fait perdre sa place).
#
# Le partial partagé existait depuis #547 et n'était pas appelé ici : encore un
# mécanisme présent et non consommé.
class MyTasksFilterTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger du haut", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @projet.project_memberships.create!(user: @other_one)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  test "le champ est là, sur les deux onglets" do
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-tasks-filter]", 1

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-tasks-filter]", 1
  end

  test "filtrer réduit « Mes tâches » au terme" do
    tache("Poser la clôture", @user)
    tache("Commander les greffons", @user)

    get my_tasks_path, params: { ancienne: 1, q: "greffons" }
    assert_select "[data-testid=my-task]", 1
    assert_match "Commander les greffons", response.body
    assert_no_match(/Poser la clôture/, response.body)
  end

  # Personne ne tape « clôture » dans un champ de filtre.
  test "les accents ne sont pas une condition d'entrée" do
    tache("Poser la clôture", @user)

    get my_tasks_path, params: { ancienne: 1, q: "cloture" }
    assert_select "[data-testid=my-task]", 1
  end

  # Le filtre porte sur ce qui est ÉCRIT SUR LA LIGNE — le projet y est.
  test "filtrer sur le nom du projet" do
    tache("Poser la clôture", @user)

    get my_tasks_path, params: { ancienne: 1, q: "verger du haut" }
    assert_select "[data-testid=my-task]", 1
  end

  # « À suivre » est sur le même écran : la laisser hors du filtre laisserait
  # des lignes sans rapport au milieu d'un écran qu'on vient de réduire.
  test "« À suivre » se filtre avec le reste" do
    chosen = tache("Poser la clôture", @user)
    patch toggle_up_next_path(chosen)

    get my_tasks_path, params: { ancienne: 1, q: "greffons" }
    assert_select "[data-testid=up-next-item]", 0
  end

  test "filtrer réduit « Ce que j'ai confié »" do
    entrust("Poser la clôture", @other_one)
    entrust("Commander les greffons", @other_one)

    get my_assigned_tasks_path, params: { ancienne: 1, q: "greffons" }
    assert_select "[data-testid=assigned-task]", 1
  end

  # Le nom de la personne est le TITRE du groupe : filtrer dessus est la
  # question qu'on pose à cet écran — « qu'est-ce que j'attends de Louis ? ».
  test "filtrer sur la personne à qui j'ai confié" do
    entrust("Poser la clôture", @other_one)

    get my_assigned_tasks_path, params: { ancienne: 1, q: @other_one.display_name.split.first.downcase }
    assert_select "[data-testid=assigned-task]", 1
  end

  test "effacer le filtre est offert, et ramène tout" do
    tache("Poser la clôture", @user)
    tache("Commander les greffons", @user)

    get my_tasks_path, params: { ancienne: 1, q: "greffons" }
    assert_select "[data-testid=my-tasks-filter-clear]", 1

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-task]", 2
    assert_select "[data-testid=my-tasks-filter-clear]", 0
  end

  private

  def tache(title, person)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: @selected_list,
                                   recordable: Todo.new, title: title)
    Current.set(user: @user) { recording.recordable.assignees << person }
    recording
  end

  def entrust(title, person) = tache(title, person)
end
