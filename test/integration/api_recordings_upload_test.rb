require "test_helper"

# Le dépôt de fichier par l'API. Avant, `POST /api/v1/recordings` acceptait
# `type=Upload` et composait la fiche SANS jamais recevoir de fichier : un agent
# qui reprend des documents d'un autre outil ne pouvait poser que des liens morts.
# Le gate de complétude ne le voyait pas — il compte les routes, pas ce qu'elles
# produisent.
class ApiRecordingsUploadTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Design", kind: "design", creator: @user)
    @vault = Recording.compose!(bucket: @project, creator: @user, recordable: Vault.new, title: "Docs et fichiers")
  end

  def upload_file(name = "document.pdf", type: "application/pdf")
    fixture_file_upload(name, type)
  end

  # `RecordingResource` sort sous `root_key :recording` — lire `["id"]` à la racine
  # ne trouve rien et échoue plus loin, sur un `find` sans id.
  def created_recording = Recording.find(response.parsed_body.fetch("recording").fetch("id"))

  # ── Le fichier arrive vraiment ─────────────────────────────────────────────

  test "deposits a file and attaches it to the upload" do
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: @vault.id, file: upload_file },
         headers: @auth
    assert_response :created

    recording = created_recording
    assert_equal "Upload", recording.recordable_type
    assert recording.recordable.file.attached?, "le fichier n'a pas été attaché"
    assert_equal "document.pdf", recording.recordable.file.filename.to_s
    assert_equal @vault, recording.parent
  end

  test "titles the upload after the filename when no title is given" do
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: @vault.id, file: upload_file },
         headers: @auth
    assert_response :created
    assert_equal "document.pdf", created_recording.title
  end

  test "an explicit title wins over the filename" do
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: @vault.id,
                   file: upload_file, title: "Offre acceptée (janvier 2023)", caption: "Signée" },
         headers: @auth
    assert_response :created
    recording = created_recording
    assert_equal "Offre acceptée (janvier 2023)", recording.title
    assert_equal "Signée", recording.recordable.caption
  end

  test "carries any content type, not just PDFs" do
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: @vault.id,
                   file: upload_file("avatar.png", type: "image/png") },
         headers: @auth
    assert_response :created
    blob = created_recording.recordable.file
    assert_equal "image/png", blob.content_type
    assert blob.byte_size.positive?
  end

  # ── Un Upload sans fichier n'a pas de sens ─────────────────────────────────

  test "refuses to compose an upload without a file" do
    assert_no_difference -> { Recording.where(recordable_type: "Upload").count } do
      post "/api/v1/recordings",
           params: { type: "Upload", project_id: @project.id, parent_id: @vault.id, title: "Vide" },
           headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "file_required", response.parsed_body.dig("error", "code")
  end

  # ── Une pièce jointe de document reste une pièce jointe de document ────────

  test "attaches a file inside a document, which raises its size ceiling" do
    document = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                  recordable: Document.new, title: "Analyse du terrain")
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: document.id, file: upload_file },
         headers: @auth
    assert_response :created

    upload = created_recording.recordable
    assert upload.attached_to_document?, "l'upload devrait se savoir dans un document"
    assert_equal Upload::DOCUMENT_MAX_BYTES, upload.max_file_bytes
  end

  # ── Les gardes de la spine tiennent ────────────────────────────────────────

  test "still requires the projecto scope" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    post "/api/v1/recordings",
         params: { type: "Upload", project_id: @project.id, parent_id: @vault.id, file: upload_file },
         headers: { "Authorization" => "Bearer #{planto.raw_token}" }
    assert_response :forbidden
  end

  test "records a creation event and subscribes the depositor" do
    assert_difference -> { Event.where(action: "created").count }, 1 do
      post "/api/v1/recordings",
           params: { type: "Upload", project_id: @project.id, parent_id: @vault.id, file: upload_file },
           headers: @auth
    end
    recording = created_recording
    assert_includes recording.subscriptions.map(&:user), @user
  end

  # ── Les autres types ne changent pas de comportement ───────────────────────

  test "a document still composes without any file" do
    post "/api/v1/recordings",
         params: { type: "Document", project_id: @project.id, parent_id: @vault.id,
                   title: "Synthèse pré-projet", body: "<div>Le terrain descend vers le nord.</div>" },
         headers: @auth
    assert_response :created
    recording = created_recording
    assert_equal "Synthèse pré-projet", recording.title
    assert_includes recording.recordable.body.to_plain_text, "descend vers le nord"
  end
end
