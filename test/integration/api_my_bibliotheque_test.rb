# frozen_string_literal: true

require "test_helper"

class ApiMyBibliothequeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @headers = auth(@user)
  end

  test "GET root lists the library for an active member" do
    get "/api/v1/my/library", headers: @headers
    assert_response :success
    body = JSON.parse(response.body)["bibliotheque"]
    assert body["root"]
    assert body["writable"]
    assert_kind_of Array, body["items"]
  end

  test "member who left is forbidden" do
    enrollment = @user.member.member_enrollments.find_by!(hub: @hub)
    enrollment.update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/library", headers: @headers
    assert_response :forbidden
  end

  test "create folder, restrict to group, hide from other member" do
    post "/api/v1/my/library/folders",
         params: { title: "Bureau" },
         headers: @headers, as: :json
    assert_response :created
    folder_id = JSON.parse(response.body).dig("dossier", "id")

    group = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: group, user: @user)
    patch "/api/v1/my/library/folders/#{folder_id}",
          params: { group_ids: [ group.id ] },
          headers: @headers, as: :json
    assert_response :success

    get "/api/v1/my/library/folders/#{folder_id}", headers: auth(users(:two))
    assert_response :not_found
  end

  test "create document and cloud link in a folder" do
    page = BibliothequeDuHub.new(@user, @hub)
    root_id = page.library.root_recording_id

    post "/api/v1/my/library/documents",
         params: { parent_id: root_id, title: "Charte", body: "<p>Bienvenue</p>" },
         headers: @headers, as: :json
    assert_response :created
    doc_id = JSON.parse(response.body).dig("document", "id")

    get "/api/v1/my/library/documents/#{doc_id}", headers: @headers
    assert_response :success
    assert_includes JSON.parse(response.body).dig("document", "body_html").to_s, "Bienvenue"

    post "/api/v1/my/library/cloud_links",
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

    post "/api/v1/my/library/import",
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

    post "/api/v1/my/library/import",
         params: { recording_id: message.id, parent_id: root_id },
         headers: @headers, as: :json
    assert_response :not_found
  end

  test "folders lists the whole tree with paths, minus folders closed to me" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    pv = Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "PV")
    secret = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: secret, group: Group.create!(hub: @hub, name: "Bureau seul"))

    get "/api/v1/my/library/folders", headers: @headers
    assert_response :success
    folders = JSON.parse(response.body)["folders"]
    assert folders.first["root"]
    row = folders.find { |d| d["id"] == pv.id }
    assert_equal [ root.title, "Gouvernance" ], row["path"]
    assert folders.index { |d| d["id"] == governance.id } < folders.index { |d| d["id"] == pv.id }
    assert_nil folders.find { |d| d["id"] == secret.id }, "un dossier fermé à la personne ne se propose pas"
  end

  test "groups lists the hub groups and says which ones I belong to" do
    mine = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: mine, user: @user)
    other = Group.create!(hub: @hub, name: "Pépinière")

    get "/api/v1/my/library/groups", headers: @headers
    assert_response :success
    groups = JSON.parse(response.body)["groups"].index_by { |g| g["id"] }
    assert groups[mine.id]["member"]
    assert_equal 1, groups[mine.id]["members_count"]
    assert_not groups[other.id]["member"]
  end

  test "restricting a folder to groups I am not in is refused" do
    page = BibliothequeDuHub.new(@user, @hub)
    folder = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Archives")
    other = Group.create!(hub: @hub, name: "Pépinière")

    patch "/api/v1/my/library/folders/#{folder.id}",
          params: { group_ids: [ other.id ] }, headers: @headers, as: :json
    assert_response :unprocessable_content
    assert_equal "would_lock_you_out", JSON.parse(response.body).dig("error", "code")
    assert_not VaultGroupGrant.exists?(recording_id: folder.id)
  end

  test "opening a folder again with an empty list removes the restriction" do
    page = BibliothequeDuHub.new(@user, @hub)
    folder = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Archives")
    group = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: group, user: @user)
    VaultGroupGrant.create!(recording: folder, group: group)

    patch "/api/v1/my/library/folders/#{folder.id}",
          params: { group_ids: [] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [], JSON.parse(response.body).dig("bibliotheque", "groups")
  end

  test "a subfolder says which ancestor restricts it" do
    page = BibliothequeDuHub.new(@user, @hub)
    parent = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Bureau")
    child = Recording.compose!(bucket: page.library, creator: @user, parent: parent, recordable: Vault.new, title: "Budget")
    group = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: group, user: @user)
    VaultGroupGrant.create!(recording: parent, group: group)

    get "/api/v1/my/library/folders/#{child.id}", headers: @headers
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
    folder = Recording.compose!(bucket: project, creator: @user, parent: vault, recordable: Vault.new, title: "Statuts")
    doc = Document.post!(folder, creator: @user, title: "Statuts 2024", body: "<p>x</p>", notify: "none")
    page = BibliothequeDuHub.new(@user, @hub)
    target = Recording.compose!(bucket: page.library, creator: @user, parent: page.library.root_recording, recordable: Vault.new, title: "Gouvernance")

    post "/api/v1/my/library/import",
         params: { recording_id: folder.id, parent_id: target.id }, headers: @headers, as: :json
    assert_response :success
    assert_equal "Library", doc.reload.bucket_type
    assert_equal target.id, folder.reload.parent_id
  end

  test "folder tiles say what they hold, items say who added them" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "PV")
    closed = Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: Group.create!(hub: @hub, name: "Bureau seul"))
    Document.post!(governance, creator: @user, title: "Charte", body: "<p>x</p>", notify: "none")

    get "/api/v1/my/library", headers: @headers
    assert_response :success
    tile = JSON.parse(response.body).dig("bibliotheque", "items").find { |i| i["id"] == governance.id }
    assert_equal({ "folders" => 1, "files" => 1 }, tile["contents"], "le sous-dossier fermé ne se compte pas")
    assert_equal @user.display_name, tile.dig("creator", "name")

    get "/api/v1/my/library/folders", headers: @headers
    row = JSON.parse(response.body)["folders"].find { |d| d["id"] == governance.id }
    assert_equal root.id, row["parent_id"]
    assert_equal 1, row["files_count"]
  end

  test "search finds by name in the folder and its subfolders, never behind a closed door" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    pv = Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "PV")
    found = Document.post!(pv, creator: @user, title: "PV assemblée 2026", body: "<p>x</p>", notify: "none")
    closed = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: Group.create!(hub: @hub, name: "Bureau seul"))
    cache = Document.post!(closed, creator: @user, title: "PV assemblée secrète", body: "<p>x</p>", notify: "none")
    elsewhere = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Academy")
    outside = Document.post!(elsewhere, creator: @user, title: "PV assemblée Academy", body: "<p>x</p>", notify: "none")

    get "/api/v1/my/library/search", params: { q: "assemblée" }, headers: @headers
    assert_response :success
    ids = JSON.parse(response.body)["items"].map { |i| i["id"] }
    assert_includes ids, found.id
    assert_includes ids, outside.id
    assert_not_includes ids, cache.id

    get "/api/v1/my/library/search", params: { q: "ASSEMBLÉE", folder_id: governance.id }, headers: @headers
    items = JSON.parse(response.body)["items"]
    assert_equal [ found.id ], items.map { |i| i["id"] }
    assert_equal [ root.title, "Gouvernance" ], items.first.dig("folder", "path")
    assert_equal "PV", items.first.dig("folder", "title")

    get "/api/v1/my/library/search", params: { q: "x" }, headers: @headers
    assert_equal [], JSON.parse(response.body)["items"], "une lettre seule ne cherche pas"
  end

  test "rename an item, never the root" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    doc = Document.post!(root, creator: @user, title: "Brouillon", body: "<p>x</p>", notify: "none")

    patch "/api/v1/my/library/items/#{doc.id}", params: { title: "  Charte du collectif " }, headers: @headers, as: :json
    assert_response :success
    assert_equal "Charte du collectif", doc.reload.title

    patch "/api/v1/my/library/items/#{doc.id}", params: { title: " " }, headers: @headers, as: :json
    assert_response :bad_request

    patch "/api/v1/my/library/items/#{root.id}", params: { title: "Autre" }, headers: @headers, as: :json
    assert_response :unprocessable_content
  end

  test "move a selection, refusing a folder into itself and a closed destination" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    pv = Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "PV")
    doc = Document.post!(root, creator: @user, title: "PV 2026", body: "<p>x</p>", notify: "none")

    post "/api/v1/my/library/move", params: { ids: [ doc.id, governance.id ], folder_id: pv.id }, headers: @headers, as: :json
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [ doc.id ], body["moved"].map { |i| i["id"] }
    assert_equal [ "into_itself" ], body["failures"].map { |f| f["code"] }
    assert_equal pv.id, doc.reload.parent_id
    assert_equal root.id, governance.reload.parent_id

    closed = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: Group.create!(hub: @hub, name: "Bureau seul"))
    post "/api/v1/my/library/move", params: { ids: [ doc.id ], folder_id: closed.id }, headers: @headers, as: :json
    assert_response :not_found
    assert_equal pv.id, doc.reload.parent_id
  end

  test "a selection never reaches what is behind a closed door" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    closed = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: Group.create!(hub: @hub, name: "Bureau seul"))
    cache = Document.post!(closed, creator: @user, title: "Secret", body: "<p>x</p>", notify: "none")

    post "/api/v1/my/library/trash", params: { ids: [ cache.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [], JSON.parse(response.body)["trashed"]
    assert_equal "active", cache.reload.status
  end

  test "trash a folder: it leaves the tree, its content follows" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    Document.post!(governance, creator: @user, title: "PV assemblée", body: "<p>x</p>", notify: "none")

    post "/api/v1/my/library/trash", params: { ids: [ governance.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [ governance.id ], JSON.parse(response.body)["trashed"]
    assert_equal "trashed", governance.reload.status

    get "/api/v1/my/library/folders", headers: @headers
    assert_not_includes JSON.parse(response.body)["folders"].map { |d| d["id"] }, governance.id
    get "/api/v1/my/library/search", params: { q: "assemblée" }, headers: @headers
    assert_equal [], JSON.parse(response.body)["items"]

    post "/api/v1/my/library/restore", params: { ids: [ governance.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal "active", governance.reload.status
    get "/api/v1/my/library/search", params: { q: "assemblée" }, headers: @headers
    assert_equal 1, JSON.parse(response.body)["items"].size
  end

  test "zip a selection: restricted subfolders stay out, the folder says it is preparing" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    group = Group.create!(hub: @hub, name: "Bureau seul")
    GroupMembership.create!(group: group, user: @user)
    closed = Recording.compose!(bucket: page.library, creator: @user, parent: governance, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: group)
    Document.post!(closed, creator: @user, title: "Secret", body: "<p>secret</p>", notify: "none")
    doc = Document.post!(governance, creator: @user, title: "Charte", body: "<p>x</p>", notify: "none")

    post "/api/v1/my/library/folders/#{governance.id}/archive", params: { ids: [ closed.id ] }, headers: @headers, as: :json
    assert_response :unprocessable_content, "un dossier restreint seul ne se zippe pas"

    assert_enqueued_with(job: VaultZipJob) do
      post "/api/v1/my/library/folders/#{governance.id}/archive", params: { ids: [] }, headers: @headers, as: :json
    end
    assert_response :accepted
    get "/api/v1/my/library/folders/#{governance.id}", headers: @headers
    assert_equal "preparing", JSON.parse(response.body).dig("bibliotheque", "archive", "state")

    VaultZipJob.perform_now(vault_recording_id: governance.id, user_id: @user.id)
    names = []
    Zip::InputStream.open(StringIO.new(governance.recordable.reload.archive.download)) do |zip|
      while (entry = zip.get_next_entry)
        names << entry.name
      end
    end
    assert_equal [ "Charte.html" ], names
    assert doc
    get "/api/v1/my/library/folders/#{governance.id}", headers: @headers
    assert_equal "ready", JSON.parse(response.body).dig("bibliotheque", "archive", "state")
  end

  test "a file page says where it lives, who sees it, and its neighbours by name" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    group = Group.create!(hub: @hub, name: "Bureau seul")
    GroupMembership.create!(group: group, user: @user)
    VaultGroupGrant.create!(recording: governance, group: group)
    a = fichier(governance, "Annexe.pdf")
    b = fichier(governance, "Budget.pdf")
    Document.post!(governance, creator: @user, title: "Charte", body: "<p>x</p>", notify: "none")

    get "/api/v1/my/library/uploads/#{b.id}", headers: @headers
    assert_response :success
    body = JSON.parse(response.body)["upload"]
    assert_equal "Gouvernance", body.dig("folder", "title")
    assert_equal [ root.title ], body.dig("folder", "path")
    assert_equal [ "Bureau seul" ], body.dig("access", "groups").map { _1["name"] }
    assert_equal a.id, body.dig("previous", "id")
    assert_equal "Charte", body.dig("next", "title")
    assert_equal({ "index" => 2, "total" => 3 }, body["position"])
  end

  test "a new version keeps the old file in the history" do
    page = BibliothequeDuHub.new(@user, @hub)
    f = fichier(page.library.root_recording, "Plan.pdf")
    sign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("v2"), filename: "Plan v2.pdf", content_type: "application/pdf",
                                                    metadata: { "api_upload" => { "user_id" => @user.id, "hub_id" => @hub.id } }).signed_id

    post "/api/v1/my/library/uploads/#{f.id}/version", params: { signed_id: sign }, headers: @headers, as: :json
    assert_response :created
    body = JSON.parse(response.body)["upload"]
    assert_equal "Plan v2.pdf", body.dig("file", "filename")
    assert_equal [ "Plan.pdf" ], body["versions"].map { _1["filename"] }
    assert_equal "Plan.pdf", f.reload.title, "le nom reste, sauf si on demande de le reprendre"
  end

  test "the trash lists what I see, restores it, and purges it for good" do
    page = BibliothequeDuHub.new(@user, @hub)
    root = page.library.root_recording
    governance = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Gouvernance")
    inside = Document.post!(governance, creator: @user, title: "PV", body: "<p>x</p>", notify: "none")
    single = Document.post!(root, creator: @user, title: "Brouillon", body: "<p>x</p>", notify: "none")
    closed = Recording.compose!(bucket: page.library, creator: @user, parent: root, recordable: Vault.new, title: "Bureau")
    VaultGroupGrant.create!(recording: closed, group: Group.create!(hub: @hub, name: "Bureau seul"))
    cache = Document.post!(closed, creator: @user, title: "Secret", body: "<p>x</p>", notify: "none")
    [ single, cache ].each(&:trash!)
    governance.trash!

    get "/api/v1/my/library/trash", headers: @headers
    assert_response :success
    ids = JSON.parse(response.body)["items"].map { _1["id"] }
    assert_equal [ governance.id, single.id ].sort, ids.sort, "le PV revient avec son dossier ; le secret reste caché"

    post "/api/v1/my/library/purge", params: { ids: [ single.id, cache.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [ single.id ], JSON.parse(response.body)["purged"]
    assert_not Recording.exists?(single.id)
    assert Recording.exists?(cache.id)

    post "/api/v1/my/library/purge", params: { all: true }, headers: @headers, as: :json
    assert_equal [ governance.id ], JSON.parse(response.body)["purged"]
    assert_not Recording.exists?(inside.id), "le contenu du dossier part avec lui"
  end

  private

  def fichier(folder, name)
    r = Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: Upload.new, title: name)
    r.recordable.file.attach(io: StringIO.new("x"), filename: name, content_type: "application/pdf")
    r.recordable.save!
    r
  end

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
