# frozen_string_literal: true

require "test_helper"

class ApiMyBibliothequeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @headers = auth(@user)
  end

  test "GET root lists the library for an active member" do
    get "/api/v1/my/bibliotheque", headers: @headers
    assert_response :success
    corps = JSON.parse(response.body)["bibliotheque"]
    assert corps["root"]
    assert corps["writable"]
    assert_kind_of Array, corps["items"]
  end

  test "member who left is forbidden" do
    enrollment = @user.member.member_enrollments.find_by!(hub: @hub)
    enrollment.update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/bibliotheque", headers: @headers
    assert_response :forbidden
  end

  test "create folder, restrict to group, hide from other member" do
    post "/api/v1/my/bibliotheque/dossiers",
         params: { title: "Bureau" },
         headers: @headers, as: :json
    assert_response :created
    dossier_id = JSON.parse(response.body).dig("dossier", "id")

    groupe = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: groupe, user: @user)
    patch "/api/v1/my/bibliotheque/dossiers/#{dossier_id}",
          params: { group_ids: [ groupe.id ] },
          headers: @headers, as: :json
    assert_response :success

    get "/api/v1/my/bibliotheque/dossiers/#{dossier_id}", headers: auth(users(:two))
    assert_response :not_found
  end

  test "create document and cloud link in a folder" do
    page = BibliothequeDuHub.new(@user, @hub)
    root_id = page.library.root_recording_id

    post "/api/v1/my/bibliotheque/documents",
         params: { parent_id: root_id, title: "Charte", body: "<p>Bienvenue</p>" },
         headers: @headers, as: :json
    assert_response :created
    doc_id = JSON.parse(response.body).dig("document", "id")

    get "/api/v1/my/bibliotheque/documents/#{doc_id}", headers: @headers
    assert_response :success
    assert_includes JSON.parse(response.body).dig("document", "body_html").to_s, "Bienvenue"

    post "/api/v1/my/bibliotheque/cloud_links",
         params: { parent_id: root_id, url: "https://drive.google.com/file/d/abc", title: "Devis" },
         headers: @headers, as: :json
    assert_response :created
    assert_equal "cloud_link", JSON.parse(response.body).dig("cloud_link", "type")
  end

  test "importer moves a project vault document into the library" do
    project = Project.create!(hub: @hub, name: "Migration", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Document.post!(vault, creator: @user, title: "Statuts", body: "<p>ASBL</p>", notify: "none")
    root_id = Library.ensure_for!(@hub, creator: @user).root_recording_id

    post "/api/v1/my/bibliotheque/importer",
         params: { recording_id: doc.id, parent_id: root_id },
         headers: @headers, as: :json
    assert_response :success
    item = JSON.parse(response.body)["item"]
    assert_equal doc.id, item["id"]
    assert_equal "document", item["type"]

    doc.reload
    assert_equal "Library", doc.bucket_type
    assert_equal root_id, doc.parent_id
  end

  test "importer refuses a non-vault recording" do
    project = Project.create!(hub: @hub, name: "Fil", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    board = project.install_tool!(kind: "message_board", name: "Fil", creator: @user).root_recording
    message = Recording.compose!(bucket: project, creator: @user, parent: board, recordable: Message.new, title: "Hello")
    root_id = Library.ensure_for!(@hub, creator: @user).root_recording_id

    post "/api/v1/my/bibliotheque/importer",
         params: { recording_id: message.id, parent_id: root_id },
         headers: @headers, as: :json
    assert_response :not_found
  end

  test "folders lists the whole tree with paths, minus folders closed to me" do
    page = BibliothequeDuHub.new(@user, @hub)
    racine = page.library.root_recording
    gouvernance = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Gouvernance")
    pv = Recording.compose!(bucket: page.library, creator: @user, parent: gouvernance, recordable: Vault.new, title: "PV")
    secret = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: secret, group: Group.create!(hub: @hub, name: "Bureau seul"))

    get "/api/v1/my/library/folders", headers: @headers
    assert_response :success
    dossiers = JSON.parse(response.body)["folders"]
    assert dossiers.first["root"]
    ligne = dossiers.find { |d| d["id"] == pv.id }
    assert_equal [ racine.title, "Gouvernance" ], ligne["path"]
    assert dossiers.index { |d| d["id"] == gouvernance.id } < dossiers.index { |d| d["id"] == pv.id }
    assert_nil dossiers.find { |d| d["id"] == secret.id }, "un dossier fermé à la personne ne se propose pas"
  end

  test "groups lists the hub groups and says which ones I belong to" do
    mien = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: mien, user: @user)
    autre = Group.create!(hub: @hub, name: "Pépinière")

    get "/api/v1/my/library/groups", headers: @headers
    assert_response :success
    groupes = JSON.parse(response.body)["groups"].index_by { |g| g["id"] }
    assert groupes[mien.id]["member"]
    assert_equal 1, groupes[mien.id]["members_count"]
    assert_not groupes[autre.id]["member"]
  end

  test "restricting a folder to groups I am not in is refused" do
    page = BibliothequeDuHub.new(@user, @hub)
    dossier = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Archives")
    autre = Group.create!(hub: @hub, name: "Pépinière")

    patch "/api/v1/my/bibliotheque/dossiers/#{dossier.id}",
          params: { group_ids: [ autre.id ] }, headers: @headers, as: :json
    assert_response :unprocessable_content
    assert_equal "would_lock_you_out", JSON.parse(response.body).dig("error", "code")
    assert_not VaultGroupGrant.exists?(recording_id: dossier.id)
  end

  test "opening a folder again with an empty list removes the restriction" do
    page = BibliothequeDuHub.new(@user, @hub)
    dossier = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Archives")
    groupe = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: groupe, user: @user)
    VaultGroupGrant.create!(recording: dossier, group: groupe)

    patch "/api/v1/my/bibliotheque/dossiers/#{dossier.id}",
          params: { group_ids: [] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [], JSON.parse(response.body).dig("bibliotheque", "groups")
  end

  test "a subfolder says which ancestor restricts it" do
    page = BibliothequeDuHub.new(@user, @hub)
    parent = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Bureau")
    enfant = Recording.compose!(bucket: page.library, creator: @user, parent: parent, recordable: Vault.new, title: "Budget")
    groupe = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: groupe, user: @user)
    VaultGroupGrant.create!(recording: parent, group: groupe)

    get "/api/v1/my/bibliotheque/dossiers/#{enfant.id}", headers: @headers
    assert_response :success
    heritage = JSON.parse(response.body).dig("bibliotheque", "inherited_restriction")
    assert_equal parent.id, heritage.dig("folder", "id")
    assert_equal [ "Comité" ], heritage["groups"].map { |g| g["name"] }
  end

  test "gestures offer « Ranger dans la Bibliothèque » on a project vault item" do
    project = Project.create!(hub: @hub, name: "Rangement", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Document.post!(vault, creator: @user, title: "Charte", body: "<p>x</p>", notify: "none")

    get "/api/v1/recordings/#{doc.id}/gestures", headers: @headers
    assert_response :success
    assert JSON.parse(response.body)["library_movable"]

    get "/api/v1/recordings/#{vault.id}/gestures", headers: @headers
    assert_response :success
    assert_not JSON.parse(response.body)["library_movable"], "la racine du coffre ne part jamais"
  end

  test "importer moves a project folder with its content" do
    project = Project.create!(hub: @hub, name: "Dossier entier", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    dossier = Recording.compose!(bucket: project, creator: @user, parent: vault, recordable: Vault.new, title: "Statuts")
    doc = Document.post!(dossier, creator: @user, title: "Statuts 2024", body: "<p>x</p>", notify: "none")
    page = BibliothequeDuHub.new(@user, @hub)
    cible = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Gouvernance")

    post "/api/v1/my/bibliotheque/importer",
         params: { recording_id: dossier.id, parent_id: cible.id }, headers: @headers, as: :json
    assert_response :success
    assert_equal "Library", doc.reload.bucket_type
    assert_equal cible.id, dossier.reload.parent_id
  end

  test "folder tiles say what they hold, items say who added them" do
    page = BibliothequeDuHub.new(@user, @hub)
    racine = page.library.root_recording
    gouvernance = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Gouvernance")
    Recording.compose!(bucket: page.library, creator: @user, parent: gouvernance, recordable: Vault.new, title: "PV")
    ferme = Recording.compose!(bucket: page.library, creator: @user, parent: gouvernance, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: ferme, group: Group.create!(hub: @hub, name: "Bureau seul"))
    Document.post!(gouvernance, creator: @user, title: "Charte", body: "<p>x</p>", notify: "none")

    get "/api/v1/my/bibliotheque", headers: @headers
    assert_response :success
    tuile = JSON.parse(response.body).dig("bibliotheque", "items").find { |i| i["id"] == gouvernance.id }
    assert_equal({ "folders" => 1, "files" => 1 }, tuile["contents"], "le sous-dossier fermé ne se compte pas")
    assert_equal @user.display_name, tuile.dig("creator", "name")

    get "/api/v1/my/library/folders", headers: @headers
    ligne = JSON.parse(response.body)["folders"].find { |d| d["id"] == gouvernance.id }
    assert_equal racine.id, ligne["parent_id"]
    assert_equal 1, ligne["files_count"]
  end

  test "search finds by name in the folder and its subfolders, never behind a closed door" do
    page = BibliothequeDuHub.new(@user, @hub)
    racine = page.library.root_recording
    gouvernance = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Gouvernance")
    pv = Recording.compose!(bucket: page.library, creator: @user, parent: gouvernance, recordable: Vault.new, title: "PV")
    trouve = Document.post!(pv, creator: @user, title: "PV assemblée 2026", body: "<p>x</p>", notify: "none")
    ferme = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: ferme, group: Group.create!(hub: @hub, name: "Bureau seul"))
    cache = Document.post!(ferme, creator: @user, title: "PV assemblée secrète", body: "<p>x</p>", notify: "none")
    ailleurs = Recording.compose!(bucket: page.library, creator: @user, parent: racine, recordable: Vault.new, title: "Academy")
    hors = Document.post!(ailleurs, creator: @user, title: "PV assemblée Academy", body: "<p>x</p>", notify: "none")

    get "/api/v1/my/library/search", params: { q: "assemblée" }, headers: @headers
    assert_response :success
    ids = JSON.parse(response.body)["items"].map { |i| i["id"] }
    assert_includes ids, trouve.id
    assert_includes ids, hors.id
    assert_not_includes ids, cache.id

    get "/api/v1/my/library/search", params: { q: "ASSEMBLÉE", folder_id: gouvernance.id }, headers: @headers
    items = JSON.parse(response.body)["items"]
    assert_equal [ trouve.id ], items.map { |i| i["id"] }
    assert_equal [ racine.title, "Gouvernance" ], items.first.dig("folder", "path")
    assert_equal "PV", items.first.dig("folder", "title")

    get "/api/v1/my/library/search", params: { q: "x" }, headers: @headers
    assert_equal [], JSON.parse(response.body)["items"], "une lettre seule ne cherche pas"
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
