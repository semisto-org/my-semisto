require "test_helper"

# v2, les dossiers d'un coffre « Docs & fichiers » :
#   POST  /api/v1/my/projects/:project_id/folders                   (créer)
#   PATCH /api/v1/my/projects/:project_id/folders/:id               (renommer)
#   GET   /api/v1/my/projects/:project_id/folders/:id/destinations  (où déplacer)
#   PATCH /api/v1/my/projects/:project_id/folders/:id/move          (déplacer)
# Ce que ce banc gèle :
# - un dossier se crée dans un dossier du projet, sous un coffre visible ;
# - la racine d'un coffre (l'outil lui-même) ne se renomme ni ne se déplace ;
# - un dossier va où la barre de sélection de la v1 l'envoie : un dossier
#   voisin, ou un cran plus haut ; toute autre cible est 422, jamais un geste
#   muet ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectFoldersTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ], hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
  end

  def dossier(project, title, parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Vault.new, title: title)
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/folders"
  def erreur = JSON.parse(response.body).dig("error", "code")
  def corps = JSON.parse(response.body)

  test "créer : dans le dossier choisi ; un nom vide est refusé" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    post base(p), params: { vault_id: plans.id, title: "  Relevés  " }, headers: ORIGIN, as: :json
    assert_response :created
    created = Recording.find(corps.dig("folder", "id"))
    assert_equal [ "Vault", plans.id, "Relevés" ], [ created.recordable_type, created.parent_id, created.title ]

    post base(p), params: { title: "À la racine" }, headers: ORIGIN, as: :json
    assert_equal @vault.id, Recording.find(corps.dig("folder", "id")).parent_id

    post base(p), params: { vault_id: plans.id, title: " " }, headers: ORIGIN, as: :json
    assert_equal "title_required", erreur
  end

  test "renommer ; la racine d'un coffre ne se renomme pas" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    patch "#{base(p)}/#{plans.id}", params: { title: "Plans signés" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Plans signés", plans.reload.title
    patch "#{base(p)}/#{plans.id}", params: { title: "" }, headers: ORIGIN, as: :json
    assert_equal "title_required", erreur
    patch "#{base(p)}/#{@vault.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_equal "root_folder", erreur
    assert_not_equal "Piraté", @vault.reload.title
  end

  test "déplacer : un dossier voisin ou un cran plus haut, rien d'autre" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    photos = dossier(p, "Photos")
    former = dossier(p, "Anciens", parent: plans)
    far = dossier(p, "Loin", parent: photos)

    get "#{base(p)}/#{plans.id}/destinations"
    assert_equal [ "Photos" ], corps["destinations"].map { _1["title"] }
    get "#{base(p)}/#{former.id}/destinations"
    assert_equal [ [ @vault.id, true ] ], corps["destinations"].map { [ _1["id"], _1["plus_haut"] ] }

    patch "#{base(p)}/#{plans.id}/move", params: { target_id: far.id }, headers: ORIGIN, as: :json
    assert_equal "invalid_destination", erreur
    patch "#{base(p)}/#{plans.id}/move", params: { target_id: former.id }, headers: ORIGIN, as: :json
    assert_equal "invalid_destination", erreur
    assert_equal @vault.id, plans.reload.parent_id

    patch "#{base(p)}/#{plans.id}/move", params: { target_id: photos.id }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal photos.id, plans.reload.parent_id
    patch "#{base(p)}/#{former.id}/move", params: { target_id: photos.id }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal photos.id, former.reload.parent_id

    get "#{base(p)}/#{@vault.id}/destinations"
    assert_equal "root_folder", erreur
  end

  test "un dossier d'un autre projet : 404" do
    p = projet("Verger")
    dossier(p, "Plans")
    other = projet("Ailleurs")
    elsewhere = dossier(other, "Ailleurs")
    post base(p), params: { vault_id: elsewhere.id, title: "Intrus" }, headers: ORIGIN, as: :json
    assert_response :not_found
    patch "#{base(p)}/#{elsewhere.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :not_found
    assert_equal "Ailleurs", elsewhere.reload.title
  end

  test "un lecteur ne crée, ne renomme ni ne déplace : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    plans = dossier(p, "Plans")
    photos = dossier(p, "Photos")
    post base(p), params: { title: "Intrus" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{plans.id}/move", params: { target_id: photos.id }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    assert_equal [ "Plans", @vault.id ], [ plans.reload.title, plans.parent_id ]
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    p = projet("Secret", hub: hubs(:catalunya), membres: [])
    plans = dossier(p, "Plans")
    memberships(:one_catalunya).delete
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :not_found
    reset!
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :unauthorized
  end
end
