require "test_helper"

# ISC-812/822 — les notes de réunion PAR L'API : lire toutes, écrire LA SIENNE
# via le recording de l'événement (patron AgendaItems). Le test central est la
# GARDE : elle vit au modèle, donc un jeton parfaitement valide dont le porteur
# vise la note d'un AUTRE est refusé en 403 `author_only` — l'API polymorphe ne
# contourne pas la règle de l'écran, elle la traduit.
class ApiMeetingNotesTest < ActionDispatch::IntegrationTest
  include WordImportTestHelper

  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @auth_one = { "Authorization" => "Bearer #{ApiToken.create!(user: @first_one, hub: @hub, name: "cli-un").raw_token}" }
    @auth_two = { "Authorization" => "Bearer #{ApiToken.create!(user: @second_one, hub: @hub, name: "cli-deux").raw_token}" }
  end

  def note_of(user, body)
    Current.user = user
    note = @entry.meeting_notes.create!(user: user, body: body)
    Current.user = nil
    note
  end

  # ── Écrire LA SIENNE : création implicite, réécriture idempotente ───────────

  test "POST écrit MA note : créée à la première écriture, réécrite ensuite — jamais deux lignes" do
    post "/api/v1/recordings/#{@recording.id}/meeting_notes", headers: @auth_one,
         params: { body: "<div>Parcelle sud — le devis est arrivé.</div>" }
    assert_response :created
    note = JSON.parse(response.body)["meeting_note"]
    assert_equal @first_one.id, note["user_id"]
    assert_equal "Parcelle sud — le devis est arrivé.", note["body"]

    post "/api/v1/recordings/#{@recording.id}/meeting_notes", headers: @auth_one,
         params: { body: "<div>Parcelle sud — second devis à demander.</div>" }
    assert_response :success
    assert_equal note["id"], JSON.parse(response.body)["meeting_note"]["id"]
    assert_equal 1, @entry.meeting_notes.where(user: @first_one).count

    patch "/api/v1/recordings/#{@recording.id}/meeting_notes/#{note["id"]}", headers: @auth_one,
          params: { body: "<div>Version corrigée.</div>" }
    assert_response :success
    assert_equal "Version corrigée.", JSON.parse(response.body)["meeting_note"]["body"]
  end

  # ── Lire TOUTES ─────────────────────────────────────────────────────────────

  test "GET liste les notes de tout le monde pour quiconque voit l'événement" do
    note_of(@first_one, "<div>Celle d'un.</div>")
    note_of(@second_one, "<div>Celle de deux.</div>")

    get "/api/v1/recordings/#{@recording.id}/meeting_notes", headers: @auth_two
    assert_response :success
    notes = JSON.parse(response.body)["meeting_notes"]
    assert_equal 2, notes.size
    assert_equal [ @first_one.id, @second_one.id ].sort, notes.map { |n| n["user_id"] }.sort
    assert notes.all? { |n| n["body_html"].present? && n["user_name"].present? }
  end

  # ── LA garde, par l'API ─────────────────────────────────────────────────────

  test "un jeton valide qui vise la note d'un AUTRE est refusé : 403 author_only" do
    note = note_of(@first_one, "<div>Parcelle sud.</div>")

    patch "/api/v1/recordings/#{@recording.id}/meeting_notes/#{note.id}", headers: @auth_two,
          params: { body: "<div>Intrusion.</div>" }
    assert_response :forbidden
    assert_equal "author_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "Parcelle sud.", note.reload.body.to_plain_text.strip
  end

  test "hors du hub ou hors d'accès, l'événement n'existe pas : 404" do
    foreign = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: @hub, role: "member")
    private = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @first_one, access: "invite_only")
    @project.update!(access: "invite_only") # l'étranger n'est pas membre du projet
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: foreign, hub: @hub, name: "cli-etranger").raw_token}" }

    get "/api/v1/recordings/#{@recording.id}/meeting_notes", headers: auth
    assert_response :not_found
    assert private.persisted?
  end

  # ── ISC-1050 (#1162) — IMPORTER UN .docx PAR L'API ─────────────────────────

  def docx(name = "notes-reunion-word.docx", type: WordImport::CONTENT_TYPE)
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files", name), type)
  end

  def import(headers:, **params)
    post "/api/v1/recordings/#{@recording.id}/meeting_notes/import", headers: headers, params: params
  end

  test "POST import écrit MA note : 201 à la création, 200 ensuite, avec les avertissements" do
    assert_difference -> { MeetingNote.count }, 1 do
      import(headers: @auth_one, file: docx)
    end
    assert_response :created
    charge = JSON.parse(response.body)
    assert_equal @first_one.id, charge.dig("meeting_note", "user_id")
    expected = Rails.root.join("test/fixtures/files/notes-reunion-word.expected.html").read
    assert_equal expected, charge.dig("meeting_note", "body_html")
    assert_equal [ { "key" => "images_ignored", "count" => 1 } ], charge["warnings"]

    # Un second import de la MÊME personne retrouve sa note : 200, jamais deux lignes.
    assert_no_difference -> { MeetingNote.count } do
      import(headers: @auth_one, file: docx, mode: "replace")
    end
    assert_response :success
    assert_equal expected, JSON.parse(response.body).dig("meeting_note", "body_html")
  end

  test "mode append recolle à la suite, defaut = append" do
    note = note_of(@first_one, "<p>Écrit à la main.</p>")

    import(headers: @auth_one, file: docx)
    assert_response :success
    body = note.reload.body.body.to_html
    assert body.start_with?("<p>Écrit à la main.</p><h2>Réunion du 8 septembre</h2>"), body[0, 120]
  end

  test "les refus de l'import sortent en codes nommés" do
    import(headers: @auth_one)
    assert_response :bad_request
    assert_equal "param_missing", JSON.parse(response.body).dig("error", "code")

    import(headers: @auth_one, file: docx("notes-reunion.html", type: "text/html"))
    assert_response :unsupported_media_type
    assert_equal "unsupported_file", JSON.parse(response.body).dig("error", "code")

    import(headers: @auth_one, file: docx("notes-reunion.html"))
    assert_response :unprocessable_entity
    assert_equal "unreadable_docx", JSON.parse(response.body).dig("error", "code")

    stub_singleton(WordImport, :taille, ->(_f) { WordImport::MAX_BYTES + 1 }) do
      import(headers: @auth_one, file: docx)
    end
    assert_equal 413, response.status
    assert_equal "file_too_large", JSON.parse(response.body).dig("error", "code")

    assert_equal 0, MeetingNote.count
  end

  test "un document sans un mot ne crée rien : 422 empty_document" do
    empty = Tempfile.new([ "vide", ".docx" ], binmode: true)
    empty.write(build_docx("<w:p></w:p>"))
    empty.rewind

    assert_no_difference -> { MeetingNote.count } do
      post "/api/v1/recordings/#{@recording.id}/meeting_notes/import", headers: @auth_one,
           params: { file: Rack::Test::UploadedFile.new(empty.path, WordImport::CONTENT_TYPE) }
    end
    assert_response :unprocessable_entity
    assert_equal "empty_document", JSON.parse(response.body).dig("error", "code")
  end

  test "sans jeton 401, sans le scope projecto 403, hors d'accès 404" do
    post "/api/v1/recordings/#{@recording.id}/meeting_notes/import", params: { file: docx }
    assert_response :unauthorized

    without_scope = ApiToken.create!(user: @first_one, hub: @hub, name: "cli-lecture", scopes: %w[network])
    import(headers: { "Authorization" => "Bearer #{without_scope.raw_token}" }, file: docx)
    assert_response :forbidden

    foreign = User.create!(email_address: "ailleurs-api-import@example.com", password: "password",
                            full_name: "Ailleurs Api")
    Membership.create!(user: foreign, hub: @hub, role: "member")
    @project.update!(access: "invite_only")
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: foreign, hub: @hub, name: "cli-etr-import").raw_token}" }
    import(headers: auth, file: docx)
    assert_response :not_found

    assert_equal 0, MeetingNote.count
  end

  test "l'OpenAPI documente la route d'import : multipart, mode, codes d'erreur" do
    spec = OpenapiGenerator.call
    path = spec["paths"]["/recordings/{recording_id}/meeting_notes/import"]
    assert path, "la route d'import doit être dans le spec servi"
    line_item = path["post"]
    assert_includes line_item.dig("requestBody", "content").keys, "multipart/form-data"
    assert_equal [ "file" ], line_item.dig("requestBody", "content", "multipart/form-data", "schema", "required")
    assert_equal %w[append replace], line_item["parameters"].first.dig("schema", "enum")
    %w[unsupported_file file_too_large unreadable_docx empty_document author_only].each do |code|
      assert_includes line_item["summary"], code
    end
  end
end
