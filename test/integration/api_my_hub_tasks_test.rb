# frozen_string_literal: true

require "test_helper"

# La section « Tâches » du collectif : un todoset hors projet, ouvert à tous les
# membres actifs, où l'on migre des listes et des tâches venues des projets.
class ApiMyHubTasksTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @autre = users(:two)
    @headers = auth(@user)
  end

  def todoset_json(headers = @headers)
    get "/api/v1/my/hub_tasks/todoset", headers: headers
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  def creer_liste(titre = "Rangement de la grange")
    todoset_id = todoset_json.dig("todoset", "id")
    post "/api/v1/todosets/#{todoset_id}/todolists", params: { title: titre }, headers: @headers, as: :json
    assert_response :created
    JSON.parse(response.body).dig("recording", "id")
  end

  def creer_tache(liste_id, titre = "Trier les outils")
    post "/api/v1/todolists/#{liste_id}/todos", params: { title: titre }, headers: @headers, as: :json
    assert_response :created
    JSON.parse(response.body).dig("recording", "id")
  end

  def projet_avec_liste
    project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user, access: "invite_only")
    project.project_memberships.create!(user: @user)
    todoset = project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    liste = Todolist.add_to!(todoset, creator: @user, title: "Semis de printemps")
    tache = TodoComposer.add!(liste, creator: @user, attrs: { title: "Commander les graines", assignee_ids: [ @user.id ] })
    [ project, liste, tache ]
  end

  test "an active member opens the section, created once, outside any project" do
    corps = todoset_json
    assert corps.dig("projet", "collectif")
    assert_equal "Tâches", corps.dig("projet", "name")
    assert_not corps.dig("projet", "read_only")
    library = Library.find_by!(hub: @hub)
    assert_equal library.todoset_recording_id, corps.dig("todoset", "id")
    assert_equal "Library", library.todoset_recording.bucket_type

    assert_no_difference "Recording.where(recordable_type: 'Todoset').count" do
      todoset_json(auth(@autre))
    end
  end

  test "a member who left is refused" do
    @user.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/hub_tasks/todoset", headers: @headers
    assert_response :forbidden
  end

  test "lists and to-dos are written through the usual doors, and every active member sees them" do
    liste_id = creer_liste
    tache_id = creer_tache(liste_id)

    corps = todoset_json(auth(@autre))
    liste = corps.dig("todoset", "listes").find { _1["id"] == liste_id }
    assert_equal [ "Trier les outils" ], liste["taches"].map { _1["title"] }
    assert_includes corps.dig("todoset", "personnes").map { _1["id"] }, @autre.id

    patch "/api/v1/recordings/#{tache_id}", params: { completed: true }, headers: auth(@autre), as: :json
    assert_response :success
    assert Recording.find(tache_id).recordable.completed?
  end

  test "a list of the section answers its gestures (bookmark), without spotlight" do
    liste_id = creer_liste
    get "/api/v1/recordings/#{liste_id}/gestures", headers: @headers
    assert_response :success
    corps = JSON.parse(response.body)
    assert_equal false, corps["spotlightable"]
    assert_equal false, corps["movable"]
    assert_equal false, corps["bookmarked"]
  end

  test "drag and drop: a to-do changes place within its list and moves to another list" do
    liste_a = creer_liste
    liste_b = creer_liste
    t1 = creer_tache(liste_a, "Un")
    t2 = creer_tache(liste_a, "Deux")

    patch "/api/v1/todolists/#{liste_a}/todos/reorder", params: { order: [ { id: t2, position: 0 }, { id: t1, position: 1 } ] }, headers: @headers, as: :json
    assert_response :no_content
    assert_operator Recording.find(t2).position, :<, Recording.find(t1).position

    patch "/api/v1/todolists/#{liste_b}/todos/reorder", params: { order: [ { id: t1, position: 0 } ] }, headers: @headers, as: :json
    assert_response :no_content
    assert_equal liste_b, Recording.find(t1).parent_id
  end

  test "a to-do is assigned to any active member, never to someone who left" do
    tache_id = creer_tache(creer_liste)

    patch "/api/v1/todos/#{tache_id}", params: { assignee_ids: [ @autre.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [ @autre.id ], Recording.find(tache_id).recordable.assignee_ids

    autre_tache = creer_tache(Recording.find(tache_id).parent_id, "Balayer")
    @autre.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    patch "/api/v1/todos/#{autre_tache}", params: { assignee_ids: [ @autre.id ] }, headers: @headers, as: :json
    assert_response :unprocessable_content
    assert_equal "not_project_members", JSON.parse(response.body).dig("error", "code")
  end

  test "the list page and the to-do page answer for the section" do
    liste_id = creer_liste
    tache_id = creer_tache(liste_id)

    get "/api/v1/my/hub_tasks/todolists/#{liste_id}", headers: @headers
    assert_response :success
    corps = JSON.parse(response.body)["project_todolist"]
    assert corps.dig("projet", "collectif")
    assert_equal "Rangement de la grange", corps.dig("liste", "title")

    get "/api/v1/my/hub_tasks/todos/#{tache_id}", headers: @headers
    assert_response :success
    corps = JSON.parse(response.body)["project_todo"]
    assert corps.dig("project", "collectif")
    assert corps.dig("project", "writable")
    assert_includes corps["people"].map { _1["id"] }, @autre.id
  end

  test "groups: a list of the section becomes a group of another one and back; the list page offers people and other lists" do
    grange = creer_liste
    verger = creer_liste("Verger")
    tache = creer_tache(verger, "Tailler")

    get "/api/v1/my/hub_tasks/todolists/#{grange}", headers: @headers
    assert_response :success
    todoset = JSON.parse(response.body).dig("project_todolist", "todoset")
    assert_equal [ verger ], todoset["autres_listes"].map { _1["id"] }
    assert_includes todoset["personnes"].map { _1["id"] }, @autre.id

    post "/api/v1/todolists/#{verger}/demote", params: { target_todolist_id: grange }, headers: @headers, as: :json
    assert_response :success
    groupe = Recording.find(verger)
    assert_equal [ "TodoGroup", grange, "Library" ], [ groupe.recordable_type, groupe.parent_id, groupe.bucket_type ]
    assert_equal verger, Recording.find(tache).parent_id

    post "/api/v1/todo_groups/#{verger}/promote", headers: @headers, as: :json
    assert_response :success
    assert_equal "Todolist", groupe.reload.recordable_type
    assert_equal Library.find_by!(hub: @hub).todoset_recording_id, groupe.parent_id
  end

  test "a project list is not reachable through the section's pages" do
    _project, liste, tache = projet_avec_liste
    get "/api/v1/my/hub_tasks/todolists/#{liste.id}", headers: @headers
    assert_response :not_found
    get "/api/v1/my/hub_tasks/todos/#{tache.id}", headers: @headers
    assert_response :not_found
  end

  test "import moves a whole project list into the section, nothing left in the project" do
    project, liste, tache = projet_avec_liste

    post "/api/v1/my/hub_tasks/import", params: { recording_id: liste.id }, headers: @headers, as: :json
    assert_response :success

    library = Library.find_by!(hub: @hub)
    liste.reload
    assert_equal library, liste.bucket
    assert_equal library.todoset_recording_id, liste.parent_id
    assert_equal library, tache.reload.bucket
    assert_equal [ @user.id ], tache.recordable.assignee_ids
    assert_not Recording.where(bucket: project, recordable_type: "Todo").exists?

    # Tout membre actif la voit, sans être membre du projet d'origine.
    corps = todoset_json(auth(@autre))
    assert_includes corps.dig("todoset", "listes").map { _1["id"] }, liste.id
  end

  test "import moves a single project to-do into a list of the section, or with the loose ones" do
    _project, _liste, tache = projet_avec_liste
    destination = creer_liste("Accueil")

    post "/api/v1/my/hub_tasks/import", params: { recording_id: tache.id, destination_id: destination }, headers: @headers, as: :json
    assert_response :success
    assert_equal destination, tache.reload.parent_id
    assert_equal "Library", tache.bucket_type

    _p2, _l2, autre_tache = projet_avec_liste
    post "/api/v1/my/hub_tasks/import", params: { recording_id: autre_tache.id }, headers: @headers, as: :json
    assert_response :success
    assert autre_tache.reload.parent.recordable.loose
  end

  test "import is refused from a project one only reads, and to a destination outside the section" do
    project, liste, tache = projet_avec_liste
    post "/api/v1/my/hub_tasks/import", params: { recording_id: liste.id }, headers: auth(@autre), as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal project, liste.reload.bucket

    _p, autre_liste, _t = projet_avec_liste
    post "/api/v1/my/hub_tasks/import", params: { recording_id: tache.id, destination_id: autre_liste.id }, headers: @headers, as: :json
    assert_response :not_found
    assert_equal project, tache.reload.bucket
  end

  test "a project to-do can also be moved into the section by « Déplacer… »" do
    project, _liste, tache = projet_avec_liste
    destination = creer_liste("Accueil")

    get "/api/v1/my/projects/#{project.id}/todos/#{tache.id}/destinations", headers: @headers
    assert_response :success
    groupe = JSON.parse(response.body).dig("destinations", "move").first
    assert groupe.dig("project", "collectif")
    assert_equal "Tâches", groupe.dig("project", "name")
    assert_includes groupe["entries"].map { _1["id"] }, destination

    patch "/api/v1/recordings/#{tache.id}/move", params: { destination_parent_id: destination }, headers: @headers, as: :json
    assert_response :success
    assert_equal "Library", tache.reload.bucket_type
  end

  test "a to-do of the section opens on its React page, and « Mes tâches » names the section" do
    liste_id = creer_liste
    tache_id = creer_tache(liste_id)
    tache = Recording.find(tache_id)

    assert_equal "/tasks/todos/#{tache_id}", LienV2.app_path(tache)
    assert_equal "/tasks/todolists/#{liste_id}", LienV2.app_path(tache.parent)
    assert_equal "/tasks", LienV2.app_path(tache.ancestor_todoset)

    ligne = MesTaches.ligne(tache, detail: true)
    assert_equal "Tâches", ligne[:project]
    assert_nil ligne[:project_id]
    assert ligne[:collectif]
    assert_equal "/tasks/todos/#{tache_id}", ligne[:lien]
  end

  test "the library folders keep their own access rule" do
    library = Library.ensure_for!(@hub, creator: @user)
    tache = Recording.find(creer_tache(creer_liste))
    assert Bibliotheque.peut_voir?(@autre, tache)
    assert Bibliotheque.dans_les_dossiers?(library.root_recording)
    assert_not Bibliotheque.dans_les_dossiers?(tache)
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
