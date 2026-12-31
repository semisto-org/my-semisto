require "test_helper"

# v2, les dossiers de projets en React :
#   GET /api/v1/my/folders       la rangée « Dossiers » de chacun de mes hubs ;
#   GET /api/v1/my/folders/:id   la page d'un dossier (projets, activité, archivés) ;
#   POST|PATCH|DELETE /api/v1/folders[/:id]   créer, renommer, supprimer, au cookie de l'écran ;
#   PATCH /api/v1/projects/:id (folder_id)    ranger un projet ;
#   GET /api/v1/my/projects/:id/settings      le select « Dossier » des réglages.
# Ce que ce banc gèle, et que la page v1 `folders#show` prouvait avant sa redirection :
# - on ne voit d'un dossier que les projets actifs qu'on peut ouvrir (jamais un modèle, un
#   projet jeté ou archivé, un projet sur invitation dont on n'est pas membre) ;
# - l'activité du dossier ne dit rien d'un projet qu'on ne voit pas ;
# - un dossier dont on ne voit aucun projet disparaît de la rangée, un dossier vide reste ;
# - un dossier d'un autre hub est un 404, jamais une lecture ni une écriture.
class ApiMyFoldersTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @elsewhere = hubs(:catalunya)
    @me = users(:one)
    @other_one = users(:two) # membre (non admin) du hub
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout : on écrit en membre
    @dossier = @hub.folders.create!(name: "Chantiers 2026", color: "#6d7a00", icon: "🌱")
    sign_in_as @me
  end

  def request_headers(hub = @hub) = { "X-Hub-Id" => hub.id.to_s }

  def read(path, hub: @hub)
    get "/api/v1#{path}", headers: request_headers(hub)
    assert_response :success
    JSON.parse(response.body)
  end

  # `membres` : les SEULS membres du projet (le créateur n'en est pas un d'office).
  def projet(name, dossier: @dossier, acces: "all_access", membres: [ @me ], statut: "active", modele: false, hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: acces, folder: dossier, is_template: modele)
      membres.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.update!(status: "archived") if statut == "archived"
      p.trash! if statut == "trashed"
      p
    end
  end

  # Un projet sur invitation sans @autre refuse l'écriture : on l'y admet le temps du geste.
  def as_writer(project)
    temporary = !project.project_memberships.exists?(user: @other_one)
    membership = project.project_memberships.create!(user: @other_one) if temporary
    Current.set(user: @other_one, hub: project.hub) { yield }
  ensure
    membership&.destroy
  end

  def racine(project, kind)
    as_writer(project) do
      (project.tools.find_by(kind: kind) || project.install_tool!(kind: kind, creator: @other_one)).root_recording
    end
  end

  # Un élément à sa place (document au coffre, message au tableau, tâche dans une liste) et son événement.
  def evenement(project, title, genre: :document, action: "updated", il_y_a: 1.hour)
    target = as_writer(project) do
      case genre
      when :document then Recording.compose!(bucket: project, creator: @other_one, parent: racine(project, "vault"), recordable: Document.new, title: title)
      when :message then Recording.compose!(bucket: project, creator: @other_one, parent: racine(project, "message_board"), recordable: Message.new, title: title)
      when :tache
        list = Recording.compose!(bucket: project, creator: @other_one, parent: racine(project, "todoset"), recordable: Todolist.new, title: "Liste de #{title}")
        Recording.compose!(bucket: project, creator: @other_one, parent: list, recordable: Todo.new, title: title)
      end
    end
    Event.create!(actor: @other_one, bucket: project, target: target, action: action, created_at: il_y_a.ago)
    target
  end

  # « a mis à jour le document « Guide » » : le titre entre guillemets (espaces insécables comprises).
  def title_of(row) = row["texte"].gsub(/[[:space:]]+/, " ")[/« (.+) »/, 1]

  # ── La page d'un dossier ────────────────────────────────────────────────

  test "la page : l'en-tête du dossier et ses projets actifs par nom, avec la ligne de la liste des projets" do
    projet("Verger des Sources")
    projet("Haie fruitière", membres: [])
    projet("Hors dossier", dossier: nil)

    page = read("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal({ "id" => @dossier.id, "hub_id" => @hub.id, "name" => "Chantiers 2026", "icon" => "🌱", "color" => "#6d7a00", "projets_total" => 2 }, page["dossier"])
    assert_equal({ "id" => @hub.id, "name" => @hub.name }, page["hub"])
    assert_equal [ "Haie fruitière", "Verger des Sources" ], page["projets"].map { _1["name"] }
    orchard = page["projets"].last
    assert_equal true, orchard["member"]
    assert_equal false, orchard["read_only"]
    assert_equal @hub.id, orchard["hub_id"]
    assert_equal 0, page["archives_total"]
  end

  test "un dossier sans couleur prend la couleur de repli du design, sans icône l'icône est nulle" do
    bare = @hub.folders.create!(name: "Nu")
    page = read("/my/folders/#{bare.id}")["my_folder"]
    assert_equal "#5b5781", page["dossier"]["color"]
    assert_nil page["dossier"]["icon"]
    assert_empty page["projets"]
    assert_empty page["activite"]
  end

  test "ni modèle, ni projet à la corbeille, ni archivé ne figurent parmi les projets ; les archivés se comptent et mènent à leur page" do
    projet("Actif")
    projet("Modèle", modele: true)
    projet("Jeté", statut: "trashed")
    projet("Rangé", statut: "archived")

    page = read("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal [ "Actif" ], page["projets"].map { _1["name"] }
    assert_equal 1, page["dossier"]["projets_total"]
    assert_equal 1, page["archives_total"], "seul l'archivé est compté : ni le modèle ni le projet jeté"

    # La page des archivés filtrée par dossier lit la même chose.
    archives = read("/my/project_archives?folder_id=#{@dossier.id}")["project_archives"]
    assert_equal [ "Rangé" ], archives["archives"].map { _1["name"] }
  end

  test "un projet sur invitation dont je ne suis pas membre n'y figure pas, ni dans les projets, ni dans le compte, ni dans l'activité" do
    projet("Ouvert", acces: "all_access", membres: [])
    secret = projet("Cercle secret", acces: "invite_only", membres: [])
    mine = projet("Cercle à moi", acces: "invite_only", membres: [ @other_one ])
    evenement(projet("Ouvert bis", membres: []), "Plan ouvert")
    evenement(secret, "Plan secret")
    evenement(mine, "Plan du cercle")
    sign_out
    sign_in_as @other_one # membre non admin : un admin du hub verrait tout, la sonde serait toujours verte

    page = read("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal [ "Cercle à moi", "Ouvert", "Ouvert bis" ], page["projets"].map { _1["name"] }
    assert_equal 3, page["dossier"]["projets_total"]
    assert_no_match(/Cercle secret|Plan secret/, response.body)
    assert_equal [ "Plan du cercle", "Plan ouvert" ], page["activite"].map { title_of(_1) }.sort
  end

  test "un admin du hub voit aussi les projets sur invitation" do
    projet("Cercle secret", acces: "invite_only", membres: [])
    memberships(:one_wallonie).update_column(:role, "admin")
    assert_equal [ "Cercle secret" ], read("/my/folders/#{@dossier.id}")["my_folder"]["projets"].map { _1["name"] }
  end

  test "un projet ouvert à tout le hub dont je ne suis pas membre se lit et s'écrit : non membre, pas en lecture seule" do
    projet("Ouvert à tous", membres: [])
    row = read("/my/folders/#{@dossier.id}")["my_folder"]["projets"].sole
    assert_equal false, row["member"]
    assert_equal false, row["read_only"], "la page d'un dossier ne montre que ce que `accessible_to` ouvre en écriture"
  end

  # ── L'activité du dossier seul ─────────────────────────────────────────

  test "l'activité : les douze derniers événements des seuls projets du dossier, dans la langue de la v1, avec un lien vers l'élément" do
    inside = projet("Haie dedans")
    outside = projet("Mare dehors", dossier: nil)
    evenement(outside, "Pas pour le dossier")
    13.times { |i| evenement(inside, "Document #{i}", il_y_a: (i + 1).hours) }
    evenement(inside, "Guide de plantation", il_y_a: 5.minutes)
    task = evenement(inside, "Commander les tuteurs", genre: :tache, action: "created", il_y_a: 6.minutes)
    message = evenement(inside, "Bienvenue au chantier", genre: :message, action: "commented", il_y_a: 7.minutes)

    activity = read("/my/folders/#{@dossier.id}")["my_folder"]["activite"]
    assert_equal 12, activity.size
    assert_no_match(/Pas pour le dossier|Recording/, response.body)
    assert_equal [ "Guide de plantation", "Commander les tuteurs", "Bienvenue au chantier" ], activity.first(3).map { title_of(_1) }

    guide, order, welcome = activity.first(3)
    assert_match(/a mis à jour le document/, guide["texte"].gsub(/[[:space:]]+/, " "))
    assert_match(/a créé la tâche/, order["texte"].gsub(/[[:space:]]+/, " "))
    assert_match(/a commenté le message/, welcome["texte"].gsub(/[[:space:]]+/, " "))
    assert_equal @other_one.display_name, guide["acteur"]
    assert_equal "Haie dedans", guide["contexte"]
    assert_in_delta 5.minutes.ago.to_f, Time.iso8601(guide["le"]).to_f, 30
    # L'élément que l'écran React lit s'y ouvre ; sinon la porte v1 (/ouvrir).
    assert_equal({ "app" => LinkV2.app_path(message) }, welcome["lien"]) if LinkV2.app_path(message)
    assert_equal({ "v1" => "/open/recording/#{task.id}" }, order["lien"]) unless LinkV2.app_path(task)
    assert guide["lien"].key?("app") || guide["lien"].key?("v1")
  end

  # ── Isolation entre hubs ────────────────────────────────────────────────

  test "le dossier d'un autre hub, ou inconnu, est un 404 qui ne dit rien de lui" do
    foreign = @elsewhere.folders.create!(name: "Fora")
    projet("Caché en Catalogne", dossier: foreign, hub: @elsewhere)

    [ foreign.id, 0 ].each do |id|
      get "/api/v1/my/folders/#{id}", headers: request_headers
      assert_response :not_found, id
      assert_no_match(/Fora|Caché/, response.body)
    end
    # Vu depuis son propre hub (dont je suis membre), il se lit, et seulement avec ses projets.
    page = read("/my/folders/#{foreign.id}", hub: @elsewhere)["my_folder"]
    assert_equal [ "Caché en Catalogne" ], page["projets"].map { _1["name"] }
    # Un hub dont je ne suis pas membre ne se choisit pas.
    forbidden = Hub.create!(name: "Flandre", slug: "flandre-#{SecureRandom.hex(4)}")
    forbidden_folder = forbidden.folders.create!(name: "Pas pour moi")
    get "/api/v1/my/folders/#{forbidden_folder.id}", headers: request_headers(forbidden)
    assert_response :unprocessable_content
    assert_no_match(/Pas pour moi/, response.body)
  end

  # ── La rangée ───────────────────────────────────────────────────────────

  test "la rangée : les dossiers de chacun de mes hubs dans l'ordre posé à la main, avec leur compte de projets visibles" do
    b = @hub.folders.create!(name: "B", position: 2)
    a = @hub.folders.create!(name: "A", position: 1)
    projet("Un", dossier: a)
    projet("Deux", dossier: a)
    projet("Trois", dossier: b)
    fora = @elsewhere.folders.create!(name: "Fora")
    projet("Quatre", dossier: fora, hub: @elsewhere)

    folders = read("/my/folders")["my_folders"]["dossiers"]
    order = folders.map { _1["name"] }
    assert_operator order.index("A"), :<, order.index("B")
    assert_equal({ "A" => 2, "B" => 1, "Fora" => 1 }, folders.to_h { [ _1["name"], _1["projets_total"] ] }.slice("A", "B", "Fora"))
    assert_equal @elsewhere.id, folders.find { _1["name"] == "Fora" }["hub_id"]
  end

  test "un dossier peuplé dont je ne vois rien disparaît de la rangée ; un dossier réellement vide reste (cible de rangement)" do
    private = @hub.folders.create!(name: "Dossier réservé")
    empty = @hub.folders.create!(name: "Dossier sans projet")
    projet("Cercle fermé", dossier: private, acces: "invite_only", membres: [])
    projet("Ouvert", dossier: @dossier, membres: [])
    sign_out
    sign_in_as @other_one

    names = read("/my/folders")["my_folders"]["dossiers"].map { _1["name"] }
    assert_includes names, "Chantiers 2026"
    assert_includes names, "Dossier sans projet"
    assert_not_includes names, "Dossier réservé"
    assert_not_nil empty
  end

  test "un hub dont je ne suis pas membre n'apporte aucun dossier à la rangée" do
    forbidden = Hub.create!(name: "Flandre", slug: "flandre-#{SecureRandom.hex(4)}")
    forbidden.folders.create!(name: "Pas pour moi")
    assert_not_includes read("/my/folders")["my_folders"]["dossiers"].map { _1["name"] }, "Pas pour moi"
  end

  test "sans connexion, 401 ; avec un jeton sans le grant projecto, 403" do
    sign_out
    get "/api/v1/my/folders", headers: request_headers
    assert_response :unauthorized
    get "/api/v1/my/folders/#{@dossier.id}", headers: request_headers
    assert_response :unauthorized

    token = ApiToken.create!(user: @me, hub: @hub, name: "banc dossiers", scopes: [ "academio" ])
    get "/api/v1/my/folders", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    get "/api/v1/my/folders/#{@dossier.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  # ── Créer, renommer, supprimer : les portes de l'écran ──────────────────

  test "créer, renommer et supprimer un dossier au cookie de l'écran ; supprimer déclasse les projets sans les supprimer" do
    assert_difference -> { @hub.folders.count }, 1 do
      post "/api/v1/folders", params: { name: "Pépinière", icon: " 🌳 ", color: "#112233" }, headers: ORIGIN.merge(request_headers), as: :json
    end
    assert_response :created
    folder = @hub.folders.find(JSON.parse(response.body).dig("folder", "id"))
    assert_equal "🌳", folder.icon

    patch "/api/v1/folders/#{folder.id}", params: { name: "Pépinière-école", color: "#445566", icon: "" }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :success
    folder.reload
    assert_equal [ "Pépinière-école", "#445566", "" ], [ folder.name, folder.color, folder.icon ]

    patch "/api/v1/folders/#{folder.id}", params: { name: "  " }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :unprocessable_content
    assert_equal "Pépinière-école", folder.reload.name

    p = projet("Dedans", dossier: folder)
    assert_difference -> { @hub.folders.count }, -1 do
      delete "/api/v1/folders/#{folder.id}", headers: ORIGIN.merge(request_headers)
    end
    assert_response :no_content
    assert_nil p.reload.folder_id
    assert Project.exists?(p.id), "le projet n'est pas supprimé, il sort du dossier"
  end

  test "renommer ou supprimer le dossier d'un autre hub est un 404 et ne touche à rien ; une écriture d'une autre origine est refusée" do
    foreign = @elsewhere.folders.create!(name: "Fora")
    patch "/api/v1/folders/#{foreign.id}", params: { name: "Piraté" }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :not_found
    delete "/api/v1/folders/#{foreign.id}", headers: ORIGIN.merge(request_headers)
    assert_response :not_found
    assert_equal "Fora", foreign.reload.name

    delete "/api/v1/folders/#{@dossier.id}", headers: { "Origin" => "https://ailleurs.example" }.merge(request_headers)
    assert_response :forbidden
    assert Folder.exists?(@dossier.id)
  end

  # ── Ranger un projet ────────────────────────────────────────────────────

  def project_i_manage
    p = projet("À ranger", dossier: nil)
    p.project_memberships.find_by!(user: @me).update!(role: "admin")
    p
  end

  test "ranger un projet que je gère : dans un dossier du hub, puis hors du dossier" do
    p = project_i_manage
    patch "/api/v1/projects/#{p.id}", params: { folder_id: @dossier.id }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :success
    assert_equal @dossier.id, p.reload.folder_id

    patch "/api/v1/projects/#{p.id}", params: { folder_id: "" }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :success
    assert_nil p.reload.folder_id
  end

  test "ranger dans le dossier d'un autre hub est un 404 et ne range rien" do
    p = project_i_manage
    foreign = @elsewhere.folders.create!(name: "Fora")
    patch "/api/v1/projects/#{p.id}", params: { folder_id: foreign.id }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :not_found
    assert_nil p.reload.folder_id
  end

  test "ranger est un réglage : un simple membre du projet est refusé, comme le select de la v1" do
    p = projet("Verger", dossier: nil) # je n'y suis que membre
    patch "/api/v1/projects/#{p.id}", params: { folder_id: @dossier.id }, headers: ORIGIN.merge(request_headers), as: :json
    assert_response :forbidden
    assert_nil p.reload.folder_id
  end

  test "les réglages du projet proposent les dossiers du hub dans l'ordre posé à la main, et le dossier courant" do
    p = project_i_manage
    p.update!(folder: @dossier)
    first = @hub.folders.create!(name: "Zèbre")
    first.update_column(:position, 1)
    @dossier.update_column(:position, 5)
    @elsewhere.folders.create!(name: "Fora")

    r = read("/my/projects/#{p.id}/settings")["project_settings"]
    assert_equal @dossier.id, r["projet"]["folder_id"]
    assert_equal [ first.id, @dossier.id ], r["dossiers"].map { _1["id"] }
    assert_not_includes r["dossiers"].map { _1["name"] }, "Fora"
  end
end
