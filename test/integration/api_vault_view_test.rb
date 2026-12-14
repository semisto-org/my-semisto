require "test_helper"

# Ce que l'écran React des documents lit de MOI sur un dossier, et les deux gestes de lecture qu'il écrit :
#   GET   /api/v1/vaults/:id                     `view` : garder ouverts, dossiers ouverts, archive zip
#   PATCH /api/v1/vaults/:id/expansion           ouvrir / replier UN dossier en place (pour moi seul)
#   PATCH /api/v1/vault_folders/keep_open        « garder les dossiers ouverts » (préférence personnelle)
# La règle de repli est celle de l'écran v1, écrite une fois (`FolderExpansion.basculer!`).
class ApiVaultViewTest < ActionDispatch::IntegrationTest
  def auth_for(user, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @auth = auth_for(@moi)
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
    @coffre = Current.set(user: @autre, hub: @hub) { @projet.install_tool!(kind: "vault", creator: @autre).root_recording }
    @a = dossier("A")
    @b = dossier("B")
  end

  def dossier(titre, projet: @projet, parent: @coffre)
    Current.set(user: @autre, hub: projet.hub) do
      Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: Vault.new, title: titre)
    end
  end

  def vue
    get "/api/v1/vaults/#{@coffre.id}", headers: @auth
    assert_response :success
    JSON.parse(response.body)["view"]
  end

  def basculer(dossier, ouvert, **options)
    patch "/api/v1/vaults/#{dossier.id}/expansion", params: { open: ouvert }, headers: @auth, as: :json, **options
  end

  def erreur = JSON.parse(response.body).dig("error", "code")

  test "la vue : rien d'ouvert, rien de gardé, aucune archive demandée" do
    assert_equal({ "keep_folders_open" => false, "open_folder_ids" => [], "archive" => { "state" => "none", "file" => nil } }, vue)
  end

  test "ouvrir un dossier : il revient dans la vue, et replier le retire" do
    basculer(@a, true)
    assert_response :no_content
    assert_equal [ @a.id ], vue["open_folder_ids"]

    basculer(@a, false)
    assert_response :no_content
    assert_equal [], vue["open_folder_ids"]
  end

  test "une ouverture est la mienne : l'autre lecteur ne voit rien d'ouvert" do
    basculer(@a, true)
    assert_equal [ @a.id ], vue["open_folder_ids"]
    get "/api/v1/vaults/#{@coffre.id}", headers: auth_for(@autre)
    assert_equal [], JSON.parse(response.body).dig("view", "open_folder_ids")
  end

  test "false part en JSON : replier ne tombe pas sur « paramètre manquant »" do
    basculer(@a, true)
    patch "/api/v1/vaults/#{@a.id}/expansion", params: { open: false }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal 0, FolderExpansion.where(user: @moi, recording: @a).count
  end

  test "garder les dossiers ouverts : tout est ouvert dans la vue, sans écrire une ligne" do
    patch "/api/v1/vault_folders/keep_open", params: { keep_open: true }, headers: @auth, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body)["keep_folders_open"]
    assert @moi.reload.keep_folders_open?
    assert_equal 0, FolderExpansion.count

    v = vue
    assert_equal true, v["keep_folders_open"]
    assert_equal [ @a.id, @b.id ].sort, v["open_folder_ids"].sort

    patch "/api/v1/vault_folders/keep_open", params: { keep_open: false }, headers: @auth, as: :json
    assert_equal false, JSON.parse(response.body)["keep_folders_open"]
    assert_equal [], vue["open_folder_ids"]
  end

  test "replier un dossier alors que tout est gardé ouvert : les autres restent ouverts, le réglage s'éteint" do
    @moi.update!(keep_folders_open: true)
    basculer(@a, false)
    assert_response :no_content
    assert_not @moi.reload.keep_folders_open?
    v = vue
    assert_equal false, v["keep_folders_open"]
    assert_equal [ @b.id ], v["open_folder_ids"], "seul le dossier replié se ferme"
  end

  test "FolderExpansion.basculer! : ouvrir écrit une ligne, replier sans réglage la retire" do
    FolderExpansion.basculer!(@a, @moi, ouvert: true)
    assert_equal 1, FolderExpansion.where(user: @moi, recording: @a).count
    FolderExpansion.basculer!(@a, @moi, ouvert: false)
    assert_equal 0, FolderExpansion.where(user: @moi, recording: @a).count
    assert_not @moi.reload.keep_folders_open?
  end

  test "l'archive : en préparation, prête (lien signé), disparue" do
    @coffre.recordable.update!(archive_requested_at: Time.current)
    assert_equal({ "state" => "preparing", "file" => nil }, vue["archive"])

    @coffre.recordable.archive.attach(io: StringIO.new("PK zip"), filename: "docs.zip", content_type: "application/zip")
    archive = vue["archive"]
    assert_equal "ready", archive["state"]
    assert_equal "docs.zip", archive.dig("file", "filename")
    assert_match %r{/rails/active_storage/blobs/}, archive.dig("file", "download_url")

    blob = @coffre.recordable.reload.archive.blob
    blob.service.delete(blob.key)
    assert_equal "missing", vue["archive"]["state"]
  end

  test "un projet archivé (en lecture seule) : chacun règle son affichage : c'est une préférence, pas une écriture du projet" do
    @projet.update_column(:status, "archived")
    basculer(@a, true)
    assert_response :no_content
    patch "/api/v1/vault_folders/keep_open", params: { keep_open: true }, headers: @auth, as: :json
    assert_response :success
  end

  test "un dossier d'un hub dont je ne suis pas membre : 404, rien d'écrit ; sans session : 401" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    projet = Current.set(user: @autre, hub: ailleurs) do
      p = Project.create!(hub: ailleurs, name: "Secret", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @autre)
      p
    end
    racine = Current.set(user: @autre, hub: ailleurs) { projet.install_tool!(kind: "vault", creator: @autre).root_recording }
    secret = dossier("Confidentiel", projet: projet, parent: racine)

    basculer(secret, true)
    assert_response :not_found
    assert_equal 0, FolderExpansion.where(recording: secret).count
    get "/api/v1/vaults/#{racine.id}", headers: @auth
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"

    patch "/api/v1/vaults/#{@a.id}/expansion", params: { open: true }, as: :json
    assert_response :unauthorized
  end
end
