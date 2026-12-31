require "test_helper"

# v2, la corbeille et les éléments archivés d'un projet, et « Projets archivés »
# du hub (GET /api/v1/my/projects/:id/trash, /archived, /my/project_archives).
# Les règles sont celles de la v1 :
# - la porte est l'appartenance (projet ouvert à tout le hub, membre du projet,
#   admin du hub) : un projet fermé ou d'un autre hub, 404 ;
# - un commentaire jeté se nomme par son extrait, un archivé parti avec son parent
#   nomme ce parent ;
# - restaurer passe par POST /recordings/:id/restore, droits d'écriture du projet ;
# - la liste des projets archivés : ceux que je peux ouvrir, la corbeille aux
#   seuls admins du hub, Désarchiver aux seuls gestionnaires.
class ApiMyProjectTrashTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @other_one).update!(role: "admin")
      p.project_memberships.find_or_create_by!(user: @me).update!(role: "member")
      p
    end
    @board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording
    @message = Recording.compose!(bucket: @projet, creator: @other_one, parent: @board, recordable: Message.new, title: "Plan de plantation")
    sign_in_as @me
  end

  def read(path, key)
    get "/api/v1#{path}", headers: { "X-Hub-Id" => @hub.id.to_s }
    JSON.parse(response.body)[key]
  end

  test "la corbeille liste ce qui est jeté, du plus récent au plus ancien, avec le délai de purge" do
    former = Recording.compose!(bucket: @projet, creator: @other_one, parent: @board, recordable: Message.new, title: "Ancien")
    former.trash!
    travel 1.minute do
      @message.trash!
    end
    r = read("/my/projects/#{@projet.id}/trash", "project_trash")
    assert_response :success
    assert_equal [ "Plan de plantation", "Ancien" ], r["elements"].map { _1["title"] }
    assert_equal TrashPurgeJob::RETENTION.in_days.to_i, r["retention_jours"]
    assert_equal @hub.id, r["projet"]["hub_id"]
    assert_not r["tronque"]
  end

  test "un élément actif ou archivé n'est pas dans la corbeille, et inversement" do
    @message.archive!
    assert_empty read("/my/projects/#{@projet.id}/trash", "project_trash")["elements"]
    assert_equal [ "Plan de plantation" ], read("/my/projects/#{@projet.id}/archived", "project_archived")["elements"].map { _1["title"] }
  end

  test "restaurer un élément jeté passe par la porte des recordings et le remet actif" do
    @message.trash!
    post "/api/v1/recordings/#{@message.id}/restore", headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :success
    assert_equal "active", @message.reload.status
    assert_empty read("/my/projects/#{@projet.id}/trash", "project_trash")["elements"]
  end

  test "un projet fermé à qui n'y a pas accès, ou d'un autre hub, est un 404" do
    closed = Current.set(user: @other_one, hub: @hub) do
      Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", creator: @other_one, access: "invite_only")
    end
    closed.project_memberships.find_or_create_by!(user: @other_one)
    get "/api/v1/my/projects/#{closed.id}/trash"
    assert_response :not_found
    get "/api/v1/my/projects/#{closed.id}/archived"
    assert_response :not_found

    # Un hub dont je ne suis pas membre : le projet n'existe pas pour moi.
    foreign = Hub.create!(name: "Hub étranger", slug: "hub-etranger")
    elsewhere = Project.create!(hub: foreign, name: "Ailleurs", kind: "circle", creator: @other_one, access: "all_access")
    get "/api/v1/my/projects/#{elsewhere.id}/trash"
    assert_response :not_found
  end

  test "un admin du hub lit la corbeille d'un projet fermé ; un projet ouvert se lit sans en être membre" do
    closed = Current.set(user: @other_one, hub: @hub) do
      Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", creator: @other_one, access: "invite_only")
    end
    open = Current.set(user: @other_one, hub: @hub) do
      Project.create!(hub: @hub, name: "Cercle ouvert", kind: "circle", creator: @other_one, access: "all_access")
    end
    get "/api/v1/my/projects/#{open.id}/trash"
    assert_response :success

    memberships(:one_wallonie).update_column(:role, "admin")
    get "/api/v1/my/projects/#{closed.id}/trash"
    assert_response :success
  end

  test "un projet à la corbeille n'a plus d'écran" do
    @projet.trash!
    get "/api/v1/my/projects/#{@projet.id}/trash"
    assert_response :not_found
  end

  test "les archivés : un élément parti avec son parent nomme ce parent" do
    tool = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @other_one).root_recording
    column = tool.children.where(recordable_type: "CardColumn").find { _1.recordable.normal? }
    Recording.compose!(bucket: @projet, creator: @other_one, parent: column, recordable: Card.new, title: "Carte A")
    column.archive_with_children!

    items = read("/my/projects/#{@projet.id}/archived", "project_archived")["elements"]
    card = items.find { _1["title"] == "Carte A" }
    assert_equal column.title, card["avec_parent"]
    assert_nil items.find { _1["title"] == column.title }["avec_parent"]
  end

  # ── Projets archivés du hub ────────────────────────────────────────────────
  test "les projets archivés : ceux que je peux ouvrir, Désarchiver pour qui gère" do
    folder = @hub.folders.create!(name: "Vergers")
    managed = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Géré", kind: "circle", creator: @other_one, access: "all_access", folder: folder)
      p.project_memberships.find_or_create_by!(user: @me).update!(role: "admin")
      p
    end
    open = Current.set(user: @other_one, hub: @hub) { Project.create!(hub: @hub, name: "Ouvert", kind: "circle", creator: @other_one, access: "all_access") }
    closed = Current.set(user: @other_one, hub: @hub) { Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @other_one, access: "invite_only") }
    [ managed, open, closed ].each { _1.update!(status: "archived") }

    r = read("/my/project_archives", "project_archives")
    assert_response :success
    assert_equal [ "Géré", "Ouvert" ], r["archives"].map { _1["name"] }
    assert_equal [ true, false ], r["archives"].map { _1["peut_desarchiver"] }
    assert_equal "Vergers", r["archives"].first["dossier"]
    assert_match(/\A#[0-9a-f]{6}\z/, r["archives"].first["pole_color"])
    assert_empty r["corbeille"]

    filter = read("/my/project_archives?folder_id=#{folder.id}", "project_archives")
    assert_equal [ "Géré" ], filter["archives"].map { _1["name"] }
    assert_equal folder.id, filter["dossier"]["id"]

    write = ->(id, status) { patch "/api/v1/projects/#{id}", params: { status: status }, headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json }
    write.call(managed.id, "active")
    assert_response :success
    assert_equal "active", managed.reload.status
  end

  test "la corbeille des projets n'est visible que des admins du hub" do
    discarded = Current.set(user: @other_one, hub: @hub) { Project.create!(hub: @hub, name: "Jeté", kind: "circle", creator: @other_one, access: "all_access") }
    discarded.trash!
    assert_empty read("/my/project_archives", "project_archives")["corbeille"]

    memberships(:one_wallonie).update_column(:role, "admin")
    r = read("/my/project_archives", "project_archives")
    assert_equal [ "Jeté" ], r["corbeille"].map { _1["name"] }
    assert r["admin_du_hub"]
  end

  test "un dossier d'un autre hub est un 404" do
    other = hubs(:catalunya).folders.create!(name: "Ailleurs")
    get "/api/v1/my/project_archives", params: { folder_id: other.id }, headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end
end
