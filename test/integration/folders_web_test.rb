require "test_helper"

class FoldersWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "create a folder, file a project into it, then archive the project" do
    assert_difference -> { Folder.count }, 1 do
      post folders_path, params: { folder: { name: "Clients 2026" } }
    end
    folder = Folder.order(:created_at).last

    patch project_path(@project), params: { project: { folder_id: folder.id } }
    assert_equal folder.id, @project.reload.folder_id

    patch project_path(@project), params: { project: { status: "archived" } }
    assert_equal "archived", @project.reload.status
  end

  test "the v1 folder page leads to the React folder page" do
    folder = @hub.folders.create!(name: "Pépinière-école", color: "#ef9b0d")
    @project.update!(folder: folder, access: "all_access")

    get folder_path(folder)
    assert_redirected_to "/app/projets/dossiers/#{folder.id}?hub=#{@hub.id}"

    # Le contenu de la page (nom, projets) se lit par l'API du même écran.
    get "/api/v1/my/folders/#{folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    corps = JSON.parse(response.body)["my_folder"]
    assert_equal "Pépinière-école", corps["dossier"]["name"]
    assert_equal [ "Jardin Dupont" ], corps["projets"].map { |l| l["name"] }
  end

  test "rename a folder" do
    folder = @hub.folders.create!(name: "Ancien nom")
    patch folder_path(folder), params: { folder: { name: "Nouveau nom" } }
    assert_redirected_to folder_path(folder)
    assert_equal "Nouveau nom", folder.reload.name
  end

  # ── #824 : icône, glisser-déposer des projets, réordonnancement ────────────

  test "a folder carries an optional emoji icon, edited with its name and colour" do
    post folders_path, params: { folder: { name: "Pépinière", icon: "🌱", color: "#6d7a00" } }
    folder = Folder.order(:created_at).last
    assert_equal "🌱", folder.icon

    # L'emoji se voit sur l'accueil ET sur la page du dossier (lue par l'API de l'écran).
    get root_path(ancienne: 1)
    assert_match "🌱", response.body
    get "/api/v1/my/folders/#{folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal "🌱", JSON.parse(response.body).dig("my_folder", "dossier", "icon")

    # Il se modifie — et se retire — avec le nom et la couleur.
    patch folder_path(folder), params: { folder: { name: "Pépinière", icon: "🌳" } }
    assert_equal "🌳", folder.reload.icon
    patch folder_path(folder), params: { folder: { name: "Pépinière", icon: "" } }
    assert_equal "", folder.reload.icon
  end

  test "filing a project into a folder, and back out, from the home page" do
    folder = @hub.folders.create!(name: "Clients 2026")

    patch filing_project_path(@project), params: { folder_id: folder.id },
          headers: { "HTTP_REFERER" => root_path }
    assert_redirected_to root_path
    assert_equal folder.id, @project.reload.folder_id

    # « hors du dossier » : un folder_id vide déclasse le projet.
    patch filing_project_path(@project), params: { folder_id: "" },
          headers: { "HTTP_REFERER" => root_path }
    assert_nil @project.reload.folder_id
  end

  test "filing never crosses hubs and never touches an invisible project" do
    autre_hub = Hub.create!(name: "Flandre", slug: "flandre-#{SecureRandom.hex(4)}")
    dossier_etranger = autre_hub.folders.create!(name: "Ailleurs")

    patch filing_project_path(@project), params: { folder_id: dossier_etranger.id }
    assert_response :not_found
    assert_nil @project.reload.folder_id
  end

  test "filing refuses a project the person cannot see" do
    # ISC-443 — `filing` réutilise la MÊME porte que `show` : un membre du hub
    # non membre d'un projet `invite_only` ne peut pas le ranger par un PATCH
    # forgé, pas plus qu'il ne peut l'ouvrir.
    cache = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @user, access: "invite_only")
    dossier = @hub.folders.create!(name: "Interne")

    sign_in_as users(:two) # membre du hub, non admin, non membre du projet
    post switch_hub_path(@hub)

    patch filing_project_path(cache), params: { folder_id: dossier.id }
    assert_response :not_found
    assert_nil cache.reload.folder_id
  end

  test "folders keep the order they were put in" do
    a = @hub.folders.create!(name: "Alpha")
    b = @hub.folders.create!(name: "Beta")
    c = @hub.folders.create!(name: "Gamma")
    # ISC-909 (#1031) — l'accueil ne liste QUE les dossiers qui mènent quelque
    # part : un dossier sans projet visible ne s'y affiche plus. Ce banc mesure
    # l'ORDRE, pas la règle de visibilité — chacun reçoit donc un projet, sinon
    # il ne mesurerait plus rien du tout.
    [ a, b, c ].each_with_index do |dossier, i|
      projet = Project.create!(hub: @hub, name: "Projet #{i}", kind: "circle",
                               creator: @user, folder: dossier)
      projet.project_memberships.create!(user: @user)
    end
    # Créés dans l'ordre, ils se suivent dans l'ordre.
    assert_equal [ a, b, c ], @hub.folders.ordered.to_a

    patch reorder_folders_path, params: { order: [ { id: c.id, position: 0 },
                                                   { id: a.id, position: 1 },
                                                   { id: b.id, position: 2 } ] },
          as: :json
    assert_response :no_content
    assert_equal [ c, a, b ], @hub.folders.ordered.reload.to_a

    # Et l'ordre survit au rechargement de l'accueil.
    get root_path(ancienne: 1)
    assert_response :success
    assert_operator response.body.index("Gamma"), :<, response.body.index("Alpha")
  end

  test "reorder ignores folders from another hub" do
    autre_hub = Hub.create!(name: "Brabant", slug: "brabant-#{SecureRandom.hex(4)}")
    etranger = autre_hub.folders.create!(name: "Pas à nous", position: 7)

    patch reorder_folders_path, params: { order: [ { id: etranger.id, position: 0 } ] }, as: :json
    assert_response :no_content
    assert_equal 7, etranger.reload.position
  end

  test "delete a folder declassifies its projects" do
    folder = @hub.folders.create!(name: "À supprimer")
    @project.update!(folder: folder)
    assert_difference -> { Folder.count }, -1 do
      delete folder_path(folder)
    end
    assert_redirected_to root_path
    assert_nil @project.reload.folder_id
  end
end
