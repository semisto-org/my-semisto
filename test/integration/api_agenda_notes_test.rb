require "test_helper"

# ISC-1069 (#1169) — LA NOTE PARTAGÉE D'UN POINT, par l'API.
#
# Le test central est la SYMÉTRIE avec l'écran : mêmes règles, mêmes refus
# nommés, même modèle. Et une asymétrie assumée avec l'ordre du jour lui-même —
# ici, PAS de garde organisateur : la note est celle de la réunion.
class ApiAgendaNotesTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @participant ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.ago, ends_at: 2.hours.from_now),
      title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])

    Current.user = @orga
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 0)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 1, duration_minutes: 20)
    Current.user = nil

    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @orga, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_participant = { "Authorization" => "Bearer #{ApiToken.create!(user: @participant, hub: @hub, name: 'cli-part').raw_token}" }
  end

  teardown { Current.user = nil }

  def chemin(item = @budget) = "/api/v1/recordings/#{@recording.id}/agenda_items/#{item.id}/note"

  # ── Nominal ─────────────────────────────────────────────────────────────────

  test "GET sur un point sans note rend une note VIDE, jamais un 404" do
    get chemin, headers: @auth
    assert_response :success
    note = JSON.parse(response.body)["agenda_note"]
    assert_equal @budget.id, note["agenda_item_id"]
    assert_equal false, note["has_note"]
    assert_equal "", note["body_text"]
    assert_nil note["last_author"]
  end

  test "PUT écrit, GET relit — et la dernière plume voyage avec" do
    put chemin, headers: @auth_participant, params: { body_html: "<div>Trois cents plants commandés</div>" }
    assert_response :success
    ecrit = JSON.parse(response.body)["agenda_note"]
    assert_equal true, ecrit["has_note"]
    assert_equal "Trois cents plants commandés", ecrit["body_text"]
    assert_equal @participant.id, ecrit.dig("last_author", "id")

    get chemin, headers: @auth
    relu = JSON.parse(response.body)["agenda_note"]
    assert_equal "Trois cents plants commandés", relu["body_text"]
    assert_includes relu["body_html"], "Trois cents plants commandés"
    assert_equal "Trois cents plants commandés", relu["excerpt"]
  end

  test "PUT est un UPSERT : jamais deux notes sur un point" do
    put chemin, headers: @auth, params: { body_html: "<div>un</div>" }
    put chemin, headers: @auth, params: { body_html: "<div>un puis deux</div>" }
    assert_equal 1, AgendaNote.where(agenda_item_id: @budget.id).count
    assert_equal "un puis deux", @budget.reload.note.plain_text
  end

  test "la sérialisation d'un POINT expose has_note et note_excerpt" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Trois cents plants</div>")
    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth
    assert_response :success
    items = JSON.parse(response.body)["agenda_items"]
    point = items.find { |i| i["id"] == @budget.id }
    assert_equal true, point["has_note"]
    assert_equal "Trois cents plants", point["note_excerpt"]

    pause = items.find { |i| i["id"] == @pause.id }
    assert_equal false, pause["has_note"]
    assert_nil pause["note_excerpt"]
  end

  # ── Les refus, un par un ────────────────────────────────────────────────────

  test "422 pause_has_no_note — une pause ne se documente pas" do
    put chemin(@pause), headers: @auth, params: { body_html: "<div>café</div>" }
    assert_response :unprocessable_content
    assert_equal "pause_has_no_note", JSON.parse(response.body).dig("error", "code")
    assert_nil @pause.reload.note
  end

  test "400 param_missing sans body_html" do
    put chemin, headers: @auth, params: {}
    assert_response :bad_request
    assert_equal "param_missing", JSON.parse(response.body).dig("error", "code")
  end

  test "404 — un point d'un AUTRE hub, et un point qui n'existe pas" do
    dehors = User.create!(email_address: "dehors@example.com", password: "password123")
    @autre_hub.memberships.create!(user: dehors)
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: dehors, hub: @autre_hub, name: 'cli-cat').raw_token}" }

    get chemin, headers: auth
    assert_response :not_found

    get "/api/v1/recordings/#{@recording.id}/agenda_items/0/note", headers: @auth
    assert_response :not_found
  end

  test "401 sans jeton" do
    get chemin
    assert_response :unauthorized
  end

  test "403 sans le scope projecto" do
    jeton = ApiToken.create!(user: @orga, hub: @hub, name: "cli-etroit", scopes: [ "academio" ])
    get chemin, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  # ── La règle de l'ISA passe aussi par l'API ─────────────────────────────────

  test "UNE SAUVEGARDE DE FOND NE VIDE JAMAIS LA NOTE, même par l'API" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Écrit la veille</div>")

    put chemin, headers: @auth, params: { body_html: "", background: "1" }

    assert_response :success
    assert_equal "Écrit la veille", @budget.reload.note.plain_text
    assert_equal "Écrit la veille", JSON.parse(response.body).dig("agenda_note", "body_text")
  end

  # ── OpenAPI + gate de complétude ────────────────────────────────────────────

  test "les deux routes sont DANS l'OpenAPI servi" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    chemins = JSON.parse(response.body)["paths"]
    entree = chemins["/recordings/{recording_id}/agenda_items/{agenda_item_id}/note"]
    assert entree, "la note de point doit être documentée"
    assert entree["get"]["summary"].present?
    assert entree["put"]["summary"].present?
    assert_includes entree["put"]["summary"], "pause_has_no_note"
  end
end
