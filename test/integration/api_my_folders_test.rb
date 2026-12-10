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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @moi = users(:one)
    @autre = users(:two) # membre (non admin) du hub
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout : on écrit en membre
    @dossier = @hub.folders.create!(name: "Chantiers 2026", color: "#6d7a00", icon: "🌱")
    sign_in_as @moi
  end

  def entetes(hub = @hub) = { "X-Hub-Id" => hub.id.to_s }

  def lire(chemin, hub: @hub)
    get "/api/v1#{chemin}", headers: entetes(hub)
    assert_response :success
    JSON.parse(response.body)
  end

  # `membres` : les SEULS membres du projet (le créateur n'en est pas un d'office).
  def projet(nom, dossier: @dossier, acces: "all_access", membres: [ @moi ], statut: "active", modele: false, hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: acces, folder: dossier, is_template: modele)
      membres.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.update!(status: "archived") if statut == "archived"
      p.trash! if statut == "trashed"
      p
    end
  end

  # Un projet sur invitation sans @autre refuse l'écriture : on l'y admet le temps du geste.
  def en_ecrivain(projet)
    provisoire = !projet.project_memberships.exists?(user: @autre)
    adhesion = projet.project_memberships.create!(user: @autre) if provisoire
    Current.set(user: @autre, hub: projet.hub) { yield }
  ensure
    adhesion&.destroy
  end

  def racine(projet, kind)
    en_ecrivain(projet) do
      (projet.tools.find_by(kind: kind) || projet.install_tool!(kind: kind, creator: @autre)).root_recording
    end
  end

  # Un élément à sa place (document au coffre, message au tableau, tâche dans une liste) et son événement.
  def evenement(projet, titre, genre: :document, action: "updated", il_y_a: 1.hour)
    cible = en_ecrivain(projet) do
      case genre
      when :document then Recording.compose!(bucket: projet, creator: @autre, parent: racine(projet, "vault"), recordable: Document.new, title: titre)
      when :message then Recording.compose!(bucket: projet, creator: @autre, parent: racine(projet, "message_board"), recordable: Message.new, title: titre)
      when :tache
        liste = Recording.compose!(bucket: projet, creator: @autre, parent: racine(projet, "todoset"), recordable: Todolist.new, title: "Liste de #{titre}")
        Recording.compose!(bucket: projet, creator: @autre, parent: liste, recordable: Todo.new, title: titre)
      end
    end
    Event.create!(actor: @autre, bucket: projet, target: cible, action: action, created_at: il_y_a.ago)
    cible
  end

  # « a mis à jour le document « Guide » » : le titre entre guillemets (espaces insécables comprises).
  def titre_de(ligne) = ligne["texte"].gsub(/[[:space:]]+/, " ")[/« (.+) »/, 1]

  # ── La page d'un dossier ────────────────────────────────────────────────

  test "la page : l'en-tête du dossier et ses projets actifs par nom, avec la ligne de la liste des projets" do
    projet("Verger des Sources")
    projet("Haie fruitière", membres: [])
    projet("Hors dossier", dossier: nil)

    page = lire("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal({ "id" => @dossier.id, "hub_id" => @hub.id, "name" => "Chantiers 2026", "icon" => "🌱", "color" => "#6d7a00", "projets_total" => 2 }, page["dossier"])
    assert_equal({ "id" => @hub.id, "name" => @hub.name }, page["hub"])
    assert_equal [ "Haie fruitière", "Verger des Sources" ], page["projets"].map { _1["name"] }
    verger = page["projets"].last
    assert_equal true, verger["member"]
    assert_equal false, verger["read_only"]
    assert_equal @hub.id, verger["hub_id"]
    assert_equal 0, page["archives_total"]
  end

  test "un dossier sans couleur prend la couleur de repli du design, sans icône l'icône est nulle" do
    nu = @hub.folders.create!(name: "Nu")
    page = lire("/my/folders/#{nu.id}")["my_folder"]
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

    page = lire("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal [ "Actif" ], page["projets"].map { _1["name"] }
    assert_equal 1, page["dossier"]["projets_total"]
    assert_equal 1, page["archives_total"], "seul l'archivé est compté : ni le modèle ni le projet jeté"

    # La page des archivés filtrée par dossier lit la même chose.
    archives = lire("/my/project_archives?folder_id=#{@dossier.id}")["project_archives"]
    assert_equal [ "Rangé" ], archives["archives"].map { _1["name"] }
  end

  test "un projet sur invitation dont je ne suis pas membre n'y figure pas, ni dans les projets, ni dans le compte, ni dans l'activité" do
    projet("Ouvert", acces: "all_access", membres: [])
    secret = projet("Cercle secret", acces: "invite_only", membres: [])
    mien = projet("Cercle à moi", acces: "invite_only", membres: [ @autre ])
    evenement(projet("Ouvert bis", membres: []), "Plan ouvert")
    evenement(secret, "Plan secret")
    evenement(mien, "Plan du cercle")
    sign_out
    sign_in_as @autre # membre non admin : un admin du hub verrait tout, la sonde serait toujours verte

    page = lire("/my/folders/#{@dossier.id}")["my_folder"]
    assert_equal [ "Cercle à moi", "Ouvert", "Ouvert bis" ], page["projets"].map { _1["name"] }
    assert_equal 3, page["dossier"]["projets_total"]
    assert_no_match(/Cercle secret|Plan secret/, response.body)
    assert_equal [ "Plan du cercle", "Plan ouvert" ], page["activite"].map { titre_de(_1) }.sort
  end

  test "un admin du hub voit aussi les projets sur invitation" do
    projet("Cercle secret", acces: "invite_only", membres: [])
    memberships(:one_wallonie).update_column(:role, "admin")
    assert_equal [ "Cercle secret" ], lire("/my/folders/#{@dossier.id}")["my_folder"]["projets"].map { _1["name"] }
  end

  test "un projet ouvert à tout le hub dont je ne suis pas membre se lit et s'écrit : non membre, pas en lecture seule" do
    projet("Ouvert à tous", membres: [])
    ligne = lire("/my/folders/#{@dossier.id}")["my_folder"]["projets"].sole
    assert_equal false, ligne["member"]
    assert_equal false, ligne["read_only"], "la page d'un dossier ne montre que ce que `accessible_to` ouvre en écriture"
  end

  # ── L'activité du dossier seul ─────────────────────────────────────────

  test "l'activité : les douze derniers événements des seuls projets du dossier, dans la langue de la v1, avec un lien vers l'élément" do
    dedans = projet("Haie dedans")
    dehors = projet("Mare dehors", dossier: nil)
    evenement(dehors, "Pas pour le dossier")
    13.times { |i| evenement(dedans, "Document #{i}", il_y_a: (i + 1).hours) }
    evenement(dedans, "Guide de plantation", il_y_a: 5.minutes)
    tache = evenement(dedans, "Commander les tuteurs", genre: :tache, action: "created", il_y_a: 6.minutes)
    message = evenement(dedans, "Bienvenue au chantier", genre: :message, action: "commented", il_y_a: 7.minutes)

    activite = lire("/my/folders/#{@dossier.id}")["my_folder"]["activite"]
    assert_equal 12, activite.size
    assert_no_match(/Pas pour le dossier|Recording/, response.body)
    assert_equal [ "Guide de plantation", "Commander les tuteurs", "Bienvenue au chantier" ], activite.first(3).map { titre_de(_1) }

    guide, commander, bienvenue = activite.first(3)
    assert_match(/a mis à jour le document/, guide["texte"].gsub(/[[:space:]]+/, " "))
    assert_match(/a créé la tâche/, commander["texte"].gsub(/[[:space:]]+/, " "))
    assert_match(/a commenté le message/, bienvenue["texte"].gsub(/[[:space:]]+/, " "))
    assert_equal @autre.display_name, guide["acteur"]
    assert_equal "Haie dedans", guide["contexte"]
    assert_in_delta 5.minutes.ago.to_f, Time.iso8601(guide["le"]).to_f, 30
    # L'élément que l'écran React lit s'y ouvre ; sinon la porte v1 (/ouvrir).
    assert_equal({ "app" => LienV2.app_path(message) }, bienvenue["lien"]) if LienV2.app_path(message)
    assert_equal({ "v1" => "/ouvrir/recording/#{tache.id}" }, commander["lien"]) unless LienV2.app_path(tache)
    assert guide["lien"].key?("app") || guide["lien"].key?("v1")
  end

  # ── Isolation entre hubs ────────────────────────────────────────────────

  test "le dossier d'un autre hub, ou inconnu, est un 404 qui ne dit rien de lui" do
    etranger = @ailleurs.folders.create!(name: "Fora")
    projet("Caché en Catalogne", dossier: etranger, hub: @ailleurs)

    [ etranger.id, 0 ].each do |id|
      get "/api/v1/my/folders/#{id}", headers: entetes
      assert_response :not_found, id
      assert_no_match(/Fora|Caché/, response.body)
    end
    # Vu depuis son propre hub (dont je suis membre), il se lit, et seulement avec ses projets.
    page = lire("/my/folders/#{etranger.id}", hub: @ailleurs)["my_folder"]
    assert_equal [ "Caché en Catalogne" ], page["projets"].map { _1["name"] }
    # Un hub dont je ne suis pas membre ne se choisit pas.
    interdit = Hub.create!(name: "Flandre", slug: "flandre-#{SecureRandom.hex(4)}")
    dossier_interdit = interdit.folders.create!(name: "Pas pour moi")
    get "/api/v1/my/folders/#{dossier_interdit.id}", headers: entetes(interdit)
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
    fora = @ailleurs.folders.create!(name: "Fora")
    projet("Quatre", dossier: fora, hub: @ailleurs)

    dossiers = lire("/my/folders")["my_folders"]["dossiers"]
    ordre = dossiers.map { _1["name"] }
    assert_operator ordre.index("A"), :<, ordre.index("B")
    assert_equal({ "A" => 2, "B" => 1, "Fora" => 1 }, dossiers.to_h { [ _1["name"], _1["projets_total"] ] }.slice("A", "B", "Fora"))
    assert_equal @ailleurs.id, dossiers.find { _1["name"] == "Fora" }["hub_id"]
  end

  test "un dossier peuplé dont je ne vois rien disparaît de la rangée ; un dossier réellement vide reste (cible de rangement)" do
    prive = @hub.folders.create!(name: "Dossier réservé")
    vide = @hub.folders.create!(name: "Dossier sans projet")
    projet("Cercle fermé", dossier: prive, acces: "invite_only", membres: [])
    projet("Ouvert", dossier: @dossier, membres: [])
    sign_out
    sign_in_as @autre

    noms = lire("/my/folders")["my_folders"]["dossiers"].map { _1["name"] }
    assert_includes noms, "Chantiers 2026"
    assert_includes noms, "Dossier sans projet"
    assert_not_includes noms, "Dossier réservé"
    assert_not_nil vide
  end

  test "un hub dont je ne suis pas membre n'apporte aucun dossier à la rangée" do
    interdit = Hub.create!(name: "Flandre", slug: "flandre-#{SecureRandom.hex(4)}")
    interdit.folders.create!(name: "Pas pour moi")
    assert_not_includes lire("/my/folders")["my_folders"]["dossiers"].map { _1["name"] }, "Pas pour moi"
  end

  test "sans connexion, 401 ; avec un jeton sans le grant projecto, 403" do
    sign_out
    get "/api/v1/my/folders", headers: entetes
    assert_response :unauthorized
    get "/api/v1/my/folders/#{@dossier.id}", headers: entetes
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "banc dossiers", scopes: [ "academio" ])
    get "/api/v1/my/folders", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    get "/api/v1/my/folders/#{@dossier.id}", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
  end

  # ── Créer, renommer, supprimer : les portes de l'écran ──────────────────

  test "créer, renommer et supprimer un dossier au cookie de l'écran ; supprimer déclasse les projets sans les supprimer" do
    assert_difference -> { @hub.folders.count }, 1 do
      post "/api/v1/folders", params: { name: "Pépinière", icon: " 🌳 ", color: "#112233" }, headers: ORIGINE.merge(entetes), as: :json
    end
    assert_response :created
    dossier = @hub.folders.find(JSON.parse(response.body).dig("folder", "id"))
    assert_equal "🌳", dossier.icon

    patch "/api/v1/folders/#{dossier.id}", params: { name: "Pépinière-école", color: "#445566", icon: "" }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :success
    dossier.reload
    assert_equal [ "Pépinière-école", "#445566", "" ], [ dossier.name, dossier.color, dossier.icon ]

    patch "/api/v1/folders/#{dossier.id}", params: { name: "  " }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :unprocessable_content
    assert_equal "Pépinière-école", dossier.reload.name

    p = projet("Dedans", dossier: dossier)
    assert_difference -> { @hub.folders.count }, -1 do
      delete "/api/v1/folders/#{dossier.id}", headers: ORIGINE.merge(entetes)
    end
    assert_response :no_content
    assert_nil p.reload.folder_id
    assert Project.exists?(p.id), "le projet n'est pas supprimé, il sort du dossier"
  end

  test "renommer ou supprimer le dossier d'un autre hub est un 404 et ne touche à rien ; une écriture d'une autre origine est refusée" do
    etranger = @ailleurs.folders.create!(name: "Fora")
    patch "/api/v1/folders/#{etranger.id}", params: { name: "Piraté" }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :not_found
    delete "/api/v1/folders/#{etranger.id}", headers: ORIGINE.merge(entetes)
    assert_response :not_found
    assert_equal "Fora", etranger.reload.name

    delete "/api/v1/folders/#{@dossier.id}", headers: { "Origin" => "https://ailleurs.example" }.merge(entetes)
    assert_response :forbidden
    assert Folder.exists?(@dossier.id)
  end

  # ── Ranger un projet ────────────────────────────────────────────────────

  def projet_que_je_gere
    p = projet("À ranger", dossier: nil)
    p.project_memberships.find_by!(user: @moi).update!(role: "admin")
    p
  end

  test "ranger un projet que je gère : dans un dossier du hub, puis hors du dossier" do
    p = projet_que_je_gere
    patch "/api/v1/projects/#{p.id}", params: { folder_id: @dossier.id }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :success
    assert_equal @dossier.id, p.reload.folder_id

    patch "/api/v1/projects/#{p.id}", params: { folder_id: "" }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :success
    assert_nil p.reload.folder_id
  end

  test "ranger dans le dossier d'un autre hub est un 404 et ne range rien" do
    p = projet_que_je_gere
    etranger = @ailleurs.folders.create!(name: "Fora")
    patch "/api/v1/projects/#{p.id}", params: { folder_id: etranger.id }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :not_found
    assert_nil p.reload.folder_id
  end

  test "ranger est un réglage : un simple membre du projet est refusé, comme le select de la v1" do
    p = projet("Verger", dossier: nil) # je n'y suis que membre
    patch "/api/v1/projects/#{p.id}", params: { folder_id: @dossier.id }, headers: ORIGINE.merge(entetes), as: :json
    assert_response :forbidden
    assert_nil p.reload.folder_id
  end

  test "les réglages du projet proposent les dossiers du hub dans l'ordre posé à la main, et le dossier courant" do
    p = projet_que_je_gere
    p.update!(folder: @dossier)
    premier = @hub.folders.create!(name: "Zèbre")
    premier.update_column(:position, 1)
    @dossier.update_column(:position, 5)
    @ailleurs.folders.create!(name: "Fora")

    r = lire("/my/projects/#{p.id}/settings")["project_settings"]
    assert_equal @dossier.id, r["projet"]["folder_id"]
    assert_equal [ premier.id, @dossier.id ], r["dossiers"].map { _1["id"] }
    assert_not_includes r["dossiers"].map { _1["name"] }, "Fora"
  end
end
