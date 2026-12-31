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
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @auth = auth_for(@me)
    @project = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
    @vault = Current.set(user: @other_one, hub: @hub) { @project.install_tool!(kind: "vault", creator: @other_one).root_recording }
    @a = folder("A")
    @b = folder("B")
  end

  def folder(title, project: @project, parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Vault.new, title: title)
    end
  end

  def view
    get "/api/v1/vaults/#{@vault.id}", headers: @auth
    assert_response :success
    JSON.parse(response.body)["view"]
  end

  def toggle(folder, open, **options)
    patch "/api/v1/vaults/#{folder.id}/expansion", params: { open: open }, headers: @auth, as: :json, **options
  end

  def error = JSON.parse(response.body).dig("error", "code")

  test "la vue : rien d'ouvert, rien de gardé, aucune archive demandée" do
    assert_equal({ "keep_folders_open" => false, "open_folder_ids" => [], "archive" => { "state" => "none", "file" => nil } }, view)
  end

  test "ouvrir un dossier : il revient dans la vue, et replier le retire" do
    toggle(@a, true)
    assert_response :no_content
    assert_equal [ @a.id ], view["open_folder_ids"]

    toggle(@a, false)
    assert_response :no_content
    assert_equal [], view["open_folder_ids"]
  end

  test "une ouverture est la mienne : l'autre lecteur ne voit rien d'ouvert" do
    toggle(@a, true)
    assert_equal [ @a.id ], view["open_folder_ids"]
    get "/api/v1/vaults/#{@vault.id}", headers: auth_for(@other_one)
    assert_equal [], JSON.parse(response.body).dig("view", "open_folder_ids")
  end

  test "false part en JSON : replier ne tombe pas sur « paramètre manquant »" do
    toggle(@a, true)
    patch "/api/v1/vaults/#{@a.id}/expansion", params: { open: false }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal 0, FolderExpansion.where(user: @me, recording: @a).count
  end

  test "garder les dossiers ouverts : tout est ouvert dans la vue, sans écrire une ligne" do
    patch "/api/v1/vault_folders/keep_open", params: { keep_open: true }, headers: @auth, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body)["keep_folders_open"]
    assert @me.reload.keep_folders_open?
    assert_equal 0, FolderExpansion.count

    v = view
    assert_equal true, v["keep_folders_open"]
    assert_equal [ @a.id, @b.id ].sort, v["open_folder_ids"].sort

    patch "/api/v1/vault_folders/keep_open", params: { keep_open: false }, headers: @auth, as: :json
    assert_equal false, JSON.parse(response.body)["keep_folders_open"]
    assert_equal [], view["open_folder_ids"]
  end

  test "replier un dossier alors que tout est gardé ouvert : les autres restent ouverts, le réglage s'éteint" do
    @me.update!(keep_folders_open: true)
    toggle(@a, false)
    assert_response :no_content
    assert_not @me.reload.keep_folders_open?
    v = view
    assert_equal false, v["keep_folders_open"]
    assert_equal [ @b.id ], v["open_folder_ids"], "seul le dossier replié se ferme"
  end

  test "FolderExpansion.basculer! : ouvrir écrit une ligne, replier sans réglage la retire" do
    FolderExpansion.toggle!(@a, @me, opened: true)
    assert_equal 1, FolderExpansion.where(user: @me, recording: @a).count
    FolderExpansion.toggle!(@a, @me, opened: false)
    assert_equal 0, FolderExpansion.where(user: @me, recording: @a).count
    assert_not @me.reload.keep_folders_open?
  end

  test "l'archive : en préparation, prête (lien signé), disparue" do
    @vault.recordable.update!(archive_requested_at: Time.current)
    assert_equal({ "state" => "preparing", "file" => nil }, view["archive"])

    @vault.recordable.archive.attach(io: StringIO.new("PK zip"), filename: "docs.zip", content_type: "application/zip")
    archive = view["archive"]
    assert_equal "ready", archive["state"]
    assert_equal "docs.zip", archive.dig("file", "filename")
    assert_match %r{/rails/active_storage/blobs/}, archive.dig("file", "download_url")

    blob = @vault.recordable.reload.archive.blob
    blob.service.delete(blob.key)
    assert_equal "missing", view["archive"]["state"]
  end

  test "un projet archivé (en lecture seule) : chacun règle son affichage : c'est une préférence, pas une écriture du projet" do
    @project.update_column(:status, "archived")
    toggle(@a, true)
    assert_response :no_content
    patch "/api/v1/vault_folders/keep_open", params: { keep_open: true }, headers: @auth, as: :json
    assert_response :success
  end

  test "un dossier d'un hub dont je ne suis pas membre : 404, rien d'écrit ; sans session : 401" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    project = Current.set(user: @other_one, hub: elsewhere) do
      p = Project.create!(hub: elsewhere, name: "Secret", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @other_one)
      p
    end
    root = Current.set(user: @other_one, hub: elsewhere) { project.install_tool!(kind: "vault", creator: @other_one).root_recording }
    secret = folder("Confidentiel", project: project, parent: root)

    toggle(secret, true)
    assert_response :not_found
    assert_equal 0, FolderExpansion.where(recording: secret).count
    get "/api/v1/vaults/#{root.id}", headers: @auth
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"

    patch "/api/v1/vaults/#{@a.id}/expansion", params: { open: true }, as: :json
    assert_response :unauthorized
  end
end
