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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "invite_only")
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @coffre = p.install_tool!(kind: "vault", creator: @autre).root_recording
      p
    end
  end

  def dossier(projet, titre, parent: @coffre)
    Current.set(user: @autre, hub: projet.hub) do
      Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: Vault.new, title: titre)
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/folders"
  def erreur = JSON.parse(response.body).dig("error", "code")
  def corps = JSON.parse(response.body)

  test "créer : dans le dossier choisi ; un nom vide est refusé" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    post base(p), params: { vault_id: plans.id, title: "  Relevés  " }, headers: ORIGINE, as: :json
    assert_response :created
    cree = Recording.find(corps.dig("folder", "id"))
    assert_equal [ "Vault", plans.id, "Relevés" ], [ cree.recordable_type, cree.parent_id, cree.title ]

    post base(p), params: { title: "À la racine" }, headers: ORIGINE, as: :json
    assert_equal @coffre.id, Recording.find(corps.dig("folder", "id")).parent_id

    post base(p), params: { vault_id: plans.id, title: " " }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur
  end

  test "renommer ; la racine d'un coffre ne se renomme pas" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    patch "#{base(p)}/#{plans.id}", params: { title: "Plans signés" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal "Plans signés", plans.reload.title
    patch "#{base(p)}/#{plans.id}", params: { title: "" }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur
    patch "#{base(p)}/#{@coffre.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_equal "root_folder", erreur
    assert_not_equal "Piraté", @coffre.reload.title
  end

  test "déplacer : un dossier voisin ou un cran plus haut, rien d'autre" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    photos = dossier(p, "Photos")
    anciens = dossier(p, "Anciens", parent: plans)
    loin = dossier(p, "Loin", parent: photos)

    get "#{base(p)}/#{plans.id}/destinations"
    assert_equal [ "Photos" ], corps["destinations"].map { _1["title"] }
    get "#{base(p)}/#{anciens.id}/destinations"
    assert_equal [ [ @coffre.id, true ] ], corps["destinations"].map { [ _1["id"], _1["plus_haut"] ] }

    patch "#{base(p)}/#{plans.id}/move", params: { target_id: loin.id }, headers: ORIGINE, as: :json
    assert_equal "invalid_destination", erreur
    patch "#{base(p)}/#{plans.id}/move", params: { target_id: anciens.id }, headers: ORIGINE, as: :json
    assert_equal "invalid_destination", erreur
    assert_equal @coffre.id, plans.reload.parent_id

    patch "#{base(p)}/#{plans.id}/move", params: { target_id: photos.id }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal photos.id, plans.reload.parent_id
    patch "#{base(p)}/#{anciens.id}/move", params: { target_id: photos.id }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal photos.id, anciens.reload.parent_id

    get "#{base(p)}/#{@coffre.id}/destinations"
    assert_equal "root_folder", erreur
  end

  test "un dossier d'un autre projet : 404" do
    p = projet("Verger")
    dossier(p, "Plans")
    autre = projet("Ailleurs")
    ailleurs = dossier(autre, "Ailleurs")
    post base(p), params: { vault_id: ailleurs.id, title: "Intrus" }, headers: ORIGINE, as: :json
    assert_response :not_found
    patch "#{base(p)}/#{ailleurs.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :not_found
    assert_equal "Ailleurs", ailleurs.reload.title
  end

  test "un lecteur ne crée, ne renomme ni ne déplace : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    plans = dossier(p, "Plans")
    photos = dossier(p, "Photos")
    post base(p), params: { title: "Intrus" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{plans.id}/move", params: { target_id: photos.id }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    assert_equal [ "Plans", @coffre.id ], [ plans.reload.title, plans.parent_id ]
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    p = projet("Secret", hub: hubs(:catalunya), membres: [])
    plans = dossier(p, "Plans")
    memberships(:one_catalunya).delete
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :not_found
    reset!
    patch "#{base(p)}/#{plans.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :unauthorized
  end
end
