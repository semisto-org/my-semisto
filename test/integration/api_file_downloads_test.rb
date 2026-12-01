require "test_helper"

# 2026-10-13 (Michael's spec) — files leave Terranova through the API: an Upload
# carries `file.download_url`, a signed and expiring ActiveStorage URL another
# server can fetch without a token; a document's rich-text attachments carry the
# same block; `GET /vaults/{id}?recursive=true` lists a whole Docs & Files tree.
class ApiFileDownloadsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Barsy", kind: "design", creator: @user)
    @vault = Recording.compose!(bucket: @project, creator: @user, recordable: Vault.new, title: "Docs et fichiers")
    @offre = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Offre")
    @pdf = upload_in(@offre, "document.pdf", "application/pdf")
  end

  def upload_in(folder, name, type)
    upload = Upload.new
    upload.file.attach(io: file_fixture(name).open, filename: name, content_type: type)
    Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: upload, title: name)
  end

  def file_block(recording_id)
    get "/api/v1/recordings/#{recording_id}", headers: @auth
    assert_response :success
    response.parsed_body.dig("recording", "file")
  end

  # Fetch an absolute URL as an anonymous client: no token, no session.
  def fetch_anonymously(url)
    get URI(url).request_uri
    follow_redirect! while response.redirect?
  end

  # ── 1. The file block on an Upload ─────────────────────────────────────────

  test "an upload carries its file metadata and a signed download_url" do
    file = file_block(@pdf.id)
    blob = @pdf.recordable.file.blob

    assert_equal "document.pdf", file["filename"]
    assert_equal "application/pdf", file["content_type"]
    assert_equal blob.byte_size, file["byte_size"]
    assert_equal blob.checksum, file["checksum"]
    assert_match %r{\Ahttp://www\.example\.com/rails/active_storage/blobs/}, file["download_url"]
    assert_in_delta FileDownload::TTL.from_now, Time.zone.parse(file["expires_at"]), 5
  end

  # v2 (onglet Documents) : la légende que la carte v1 affiche sous le nom.
  test "an upload carries its caption, null when there is none" do
    @pdf.recordable.update!(caption: "Plan signé par le client")
    get "/api/v1/vaults/#{@offre.id}", headers: @auth
    assert_response :success
    item = response.parsed_body.dig("vault", "items").find { |r| r["id"] == @pdf.id }
    assert_equal "Plan signé par le client", item["caption"]

    @pdf.recordable.update!(caption: "")
    get "/api/v1/recordings/#{@pdf.id}", headers: @auth
    assert response.parsed_body["recording"].key?("caption")
    assert_nil response.parsed_body.dig("recording", "caption")
    get "/api/v1/recordings/#{@vault.id}", headers: @auth
    assert_not response.parsed_body["recording"].key?("caption"), "seul un fichier porte une légende"
  end

  test "lists carry the file block too" do
    get "/api/v1/recordings", params: { type: "Upload", project_id: @project.id }, headers: @auth
    assert_response :success
    row = response.parsed_body["recordings"].find { |r| r["id"] == @pdf.id }
    assert row.dig("file", "download_url").present?
  end

  test "other recordables carry no file block" do
    get "/api/v1/recordings/#{@vault.id}", headers: @auth
    assert_not response.parsed_body["recording"].key?("file")
  end

  # ── 2. The URL downloads the file without any authentication ───────────────

  test "the download_url fetches the very file, without token or session" do
    file = file_block(@pdf.id)
    fetch_anonymously(file["download_url"])

    assert_response :success
    assert_equal file["checksum"], Digest::MD5.base64digest(response.body)
    assert_equal file_fixture("document.pdf").binread.bytesize, response.body.bytesize
  end

  # ── 3. It expires ──────────────────────────────────────────────────────────

  test "the download_url is refused once expires_at is past" do
    url = file_block(@pdf.id)["download_url"]

    travel FileDownload::TTL + 1.minute do
      get URI(url).request_uri
      assert_response :not_found
    end
  end

  # ── 4. No access, no URL ───────────────────────────────────────────────────

  test "a token without access to the project gets no download_url" do
    # An Academy session is the one kind of project a hub member cannot read
    # without being invited (`Project.readable_in_hub`).
    academy = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", access: "invite_only", creator: @user)
    coffre = Recording.compose!(bucket: academy, creator: @user, recordable: Vault.new, title: "Docs")
    fichier = upload_in(coffre, "document.pdf", "application/pdf")

    autre = ApiToken.create!(user: users(:two), hub: @hub, name: "autre", scopes: %w[projecto])
    entetes = { "Authorization" => "Bearer #{autre.raw_token}" }

    get "/api/v1/recordings/#{fichier.id}", headers: entetes
    assert_response :not_found
    assert_not_includes response.body, "download_url"

    get "/api/v1/vaults/#{coffre.id}", params: { recursive: true }, headers: entetes
    assert_response :not_found

    get "/api/v1/recordings", params: { type: "Upload" }, headers: entetes
    assert_not_includes response.parsed_body["recordings"].map { |r| r["id"] }, fichier.id
  end

  # ── Rich-text attachments of a document ────────────────────────────────────

  test "files dropped in a document body come out in attachments" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open,
                                                  filename: "Présentation commentée.pdf", content_type: "application/pdf")
    document = Document.post!(@vault, creator: @user, title: "Présentation",
                                      body: "<p>Voir la pièce :</p><action-text-attachment sgid=\"#{blob.attachable_sgid}\"></action-text-attachment>")

    get "/api/v1/recordings/#{document.id}", headers: @auth
    assert_response :success
    attachments = response.parsed_body.dig("recording", "attachments")
    assert_equal [ "Présentation commentée.pdf" ], attachments.map { |a| a["filename"] }
    assert_equal blob.checksum, attachments.first["checksum"]

    fetch_anonymously(attachments.first["download_url"])
    assert_response :success
    assert_equal blob.checksum, Digest::MD5.base64digest(response.body)
  end

  test "a document without attachments says so with an empty array" do
    document = Document.post!(@vault, creator: @user, title: "Note", body: "<p>Rien</p>")
    get "/api/v1/recordings/#{document.id}", headers: @auth
    assert_equal [], response.parsed_body.dig("recording", "attachments")
  end

  # ── GET /vaults/{id} ───────────────────────────────────────────────────────

  test "a vault lists its sub-folders and items, without descending by default" do
    lien = CloudLink.post!(@vault, creator: @user, url: "https://drive.google.com/x", service: "google_drive",
                                   notes: nil, title: "Plan Drive")

    get "/api/v1/vaults/#{@vault.id}", headers: @auth
    assert_response :success
    vault = response.parsed_body["vault"]

    assert_equal @vault.id, vault["id"]
    assert_equal [ "Offre" ], vault["folders"].map { |f| f["title"] }
    assert_not vault["folders"].first.key?("items"), "a non-recursive listing does not open sub-folders"
    item = vault["items"].find { |i| i["id"] == lien.id }
    assert_equal "https://drive.google.com/x", item.dig("cloud_link", "url")
    assert_equal false, response.parsed_body["truncated"]
  end

  test "recursive=true returns the whole tree with a download_url for every file" do
    analyses = Recording.compose!(bucket: @project, creator: @user, parent: @offre, recordable: Vault.new, title: "Analyses de sol")
    photo = upload_in(analyses, "avatar.png", "image/png")

    get "/api/v1/vaults/#{@vault.id}", params: { recursive: true }, headers: @auth
    assert_response :success
    offre = response.parsed_body.dig("vault", "folders").find { |f| f["id"] == @offre.id }

    assert_equal [ @pdf.id ], offre["items"].map { |i| i["id"] }
    assert offre["items"].first.dig("file", "download_url").present?
    sol = offre["folders"].find { |f| f["id"] == analyses.id }
    assert_equal [ "avatar.png" ], sol["items"].map { |i| i.dig("file", "filename") }
    assert_equal photo.recordable.file.blob.checksum, sol["items"].first.dig("file", "checksum")
  end

  test "trashed items stay out of the tree" do
    @pdf.update!(status: "trashed")
    get "/api/v1/vaults/#{@offre.id}", headers: @auth
    assert_equal [], response.parsed_body.dig("vault", "items")
  end

  test "an id that is not a vault is a 404" do
    get "/api/v1/vaults/#{@pdf.id}", headers: @auth
    assert_response :not_found
  end

  test "a tree larger than the item budget comes back truncated" do
    upload_in(@offre, "avatar.png", "image/png")
    stub_const(Api::V1::Contenu::VaultItemsController, :MAX_ITEMS, 1) do
      get "/api/v1/vaults/#{@vault.id}", params: { recursive: true }, headers: @auth
    end
    assert response.parsed_body["truncated"]
    assert_equal 1, response.parsed_body.dig("vault", "folders", 0, "items").size
  end

  # ── The MCP says it ────────────────────────────────────────────────────────

  test "the catalogue the MCP reads mentions the download_url" do
    ops = Mcp::ApiCatalog.new.search(query: "download_url")
    keys = ops.map(&:key)
    assert_includes keys, "GET /vaults/{id}"
    assert_includes keys, "GET /recordings/{id}"
  end

  private

  def stub_const(klass, name, value)
    old = klass.const_get(name)
    klass.send(:remove_const, name)
    klass.const_set(name, value)
    yield
  ensure
    klass.send(:remove_const, name)
    klass.const_set(name, old)
  end
end
