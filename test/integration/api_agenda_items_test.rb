require "test_helper"

# ISC-811/822 — l'ordre du jour PAR L'API : CRUD + reorder via le recording de
# l'événement (patron CampfireLines). Le test central est la GARDE : elle vit au
# modèle, donc un jeton parfaitement valide dont le porteur n'organise pas
# l'événement est refusé en 403 `organizers_only` — l'API polymorphe ne
# contourne pas la règle de l'écran, elle la traduit.
class ApiAgendaItemsTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @reader = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @reader ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @auth_organizer = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: "cli-orga").raw_token}" }
    @auth_reader = { "Authorization" => "Bearer #{ApiToken.create!(user: @reader, hub: @hub, name: "cli-lecteur").raw_token}" }
  end

  def create!(attrs)
    Current.user = @organizer
    item = @entry.agenda_items.create!(attrs)
    Current.user = nil
    item
  end

  # ── CRUD + reorder par un organisateur ──────────────────────────────────────

  test "l'organisateur gère l'ODJ de bout en bout par l'API" do
    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "point", title: "Météo et tour d'ouverture", owner_id: @organizer.id, duration_minutes: 15 }
    assert_response :created
    point = JSON.parse(response.body)["agenda_item"]
    assert_equal "point", point["kind"]
    assert_equal @organizer.id, point["owner_id"]

    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "pause", duration_minutes: 45 }
    assert_response :created
    pause = JSON.parse(response.body)["agenda_item"]
    assert_equal "Pause", pause["title"] # le titre par défaut d'une pause

    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    assert_response :success
    items = JSON.parse(response.body)["agenda_items"]
    assert_equal [ "point", "pause" ], items.map { |i| i["kind"] }

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/reorder", headers: @auth_organizer,
          params: { order: [ { id: pause["id"], position: 0 }, { id: point["id"], position: 1 } ] }, as: :json
    assert_response :success
    assert_equal [ pause["id"], point["id"] ],
                 JSON.parse(response.body)["agenda_items"].map { |i| i["id"] }

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point["id"]}", headers: @auth_organizer,
          params: { title: "Météo", duration_minutes: 20 }
    assert_response :success
    assert_equal 20, JSON.parse(response.body)["agenda_item"]["duration_minutes"]

    delete "/api/v1/recordings/#{@recording.id}/agenda_items/#{pause["id"]}", headers: @auth_organizer
    assert_response :no_content
    assert_not AgendaItem.exists?(pause["id"])
  end

  test "les invariants du modèle passent par l'API : pause sans porteur, point sans titre" do
    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "pause", owner_id: @organizer.id, duration_minutes: 45 }
    assert_response :unprocessable_content

    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "point", title: "" }
    assert_response :unprocessable_content
  end

  # ── LA garde, par l'API ─────────────────────────────────────────────────────

  test "un jeton valide dont le porteur n'organise pas est refusé : la garde du modèle tient par l'API" do
    item = create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)

    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_reader,
         params: { kind: "point", title: "Intrusion" }
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{item.id}", headers: @auth_reader,
          params: { title: "Réécrit" }
    assert_response :forbidden

    delete "/api/v1/recordings/#{@recording.id}/agenda_items/#{item.id}", headers: @auth_reader
    assert_response :forbidden
    assert AgendaItem.exists?(item.id)

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/reorder", headers: @auth_reader,
          params: { order: [ { id: item.id, position: 5 } ] }, as: :json
    assert_response :forbidden
    assert_equal 0, item.reload.position

    # La LECTURE, elle, reste ouverte à qui voit l'événement.
    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_reader
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["agenda_items"].size
  end

  test "isolation : un recording d'un autre type ou hors portée est un 404" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @organizer).root_recording
    get "/api/v1/recordings/#{board.id}/agenda_items", headers: @auth_organizer
    assert_response :not_found
  end

  test "les mutations par l'API diffusent aussi la section (D6)" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])
    broadcasts = capture_broadcasts(stream) do
      post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
           params: { kind: "point", title: "Depuis le CLI", duration_minutes: 10 }
    end
    assert_equal 1, broadcasts.size
  end

  # ── ISC-1063 (#1168) — « traité » / « à traiter » par l'API ─────────────────

  test "PATCH cover marque le point traité, DELETE cover le rouvre — la sérialisation le dit" do
    point = create!(kind: "point", title: "Budget pépinière", position: 0)

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover", headers: @auth_organizer
    assert_response :success
    render = JSON.parse(response.body)["agenda_item"]
    assert render["covered"]
    assert render["covered_at"].present?
    assert_equal @organizer.id, render.dig("covered_by", "id")
    assert_equal "covered", render["state"]
    assert point.reload.covered?

    delete "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover", headers: @auth_organizer
    assert_response :success
    render = JSON.parse(response.body)["agenda_item"]
    assert_not render["covered"]
    assert_nil render["covered_at"]
    assert_nil render["covered_by"]
    assert_equal "pending", render["state"]
  end

  test "LE CŒUR par l'API — couvrir un point non courant ne déplace pas le curseur" do
    weather = create!(kind: "point", title: "Météo", position: 0)
    budget = create!(kind: "point", title: "Budget", position: 1)
    @entry.update!(starts_at: 1.hour.ago)
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)
    from = @entry.reload.current_agenda_item_since

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{budget.id}/cover", headers: @auth_organizer
    assert_response :success

    assert_equal weather.id, @entry.reload.current_agenda_item_id
    assert_equal from, @entry.current_agenda_item_since

    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    states = JSON.parse(response.body)["agenda_items"].to_h { |i| [ i["title"], i["state"] ] }
    assert_equal({ "Météo" => "current", "Budget" => "covered" }, states)
  end

  test "une PAUSE : 422 pause_not_coverable" do
    pause = create!(kind: "pause", position: 0, duration_minutes: 20)

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{pause.id}/cover", headers: @auth_organizer
    assert_response :unprocessable_content
    assert_equal "pause_not_coverable", JSON.parse(response.body).dig("error", "code")
    assert_not pause.reload.covered?
  end

  test "les refus nommés : 403 organizers_only, 404 autre hub, 401 sans jeton, 403 sans scope" do
    point = create!(kind: "point", title: "Budget", position: 0)

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover", headers: @auth_reader
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_not point.reload.covered?

    delete "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover", headers: @auth_reader
    assert_response :forbidden

    other = Project.create!(hub: hubs(:catalunya), name: "Fora", kind: "circle", creator: @organizer)
    agenda = other.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    elsewhere = Recording.compose!(bucket: other, creator: @organizer, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Ailleurs")
    patch "/api/v1/recordings/#{elsewhere.id}/agenda_items/#{point.id}/cover", headers: @auth_organizer
    assert_response :not_found

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover"
    assert_response :unauthorized

    without_scope = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: 'planto', scopes: %w[planto]).raw_token}" }
    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/cover", headers: without_scope
    assert_response :forbidden
    assert_not point.reload.covered?
  end

  test "l'OpenAPI SERVI documente les deux routes" do
    get "/api/v1/openapi", headers: @auth_organizer
    assert_response :success
    path = JSON.parse(response.body).dig("paths", "/recordings/{recording_id}/agenda_items/{id}/cover")
    assert path.present?, "la route cover doit être documentée"
    assert path["patch"].present?
    assert path["delete"].present?
    assert_match(/cursor/i, path.dig("patch", "summary"))
  end
  # ── LE DESCRIPTIF (#1254), par l'API ───────────────────────────────────────

  test "l'API lit et écrit le descriptif : trois clés, POST et PATCH, effacement compris" do
    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "point", title: "Budget 2026",
                   description: "<p>On arbitre la pépinière avant l'hiver.</p>" }
    assert_response :created
    render = JSON.parse(response.body)["agenda_item"]
    assert render["has_description"]
    assert_includes render["description_html"], "pépinière"
    assert_equal "On arbitre la pépinière avant l'hiver.", render["description_text"]

    id = render["id"]
    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{id}", headers: @auth_organizer,
          params: { description: "<p>Second jet.</p>" }
    assert_response :success
    assert_equal "Second jet.", JSON.parse(response.body)["agenda_item"]["description_text"]

    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    read = JSON.parse(response.body)["agenda_items"].first
    assert read["has_description"]
    assert_equal "Second jet.", read["description_text"]

    # Vider est un geste : le descriptif part, et les trois clés le disent.
    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{id}", headers: @auth_organizer,
          params: { description: "<div><br></div>" }
    assert_response :success
    empty = JSON.parse(response.body)["agenda_item"]
    assert_not empty["has_description"]
    assert_equal "", empty["description_html"]
    assert_equal "", empty["description_text"]
    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: id).count
  end

  test "un point SANS descriptif se sérialise en descriptif vide, jamais en nil bancal" do
    create!(kind: "point", title: "Divers", position: 0)

    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    read = JSON.parse(response.body)["agenda_items"].first
    assert_equal false, read["has_description"]
    assert_equal "", read["description_html"]
    assert_equal "", read["description_text"]
  end

  test "une PAUSE avec descriptif : 422 avec le message de validation" do
    post "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer,
         params: { kind: "pause", duration_minutes: 45, description: "<p>Tartes.</p>" }

    assert_response :unprocessable_content
    assert_match(/doit être vide/, response.body)
    assert_equal 0, @entry.agenda_items.count
  end

  test "écrire le descriptif par un jeton qui n'organise pas : 403 organizers_only" do
    point = create!(kind: "point", title: "Budget", position: 0)

    patch "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}", headers: @auth_reader,
          params: { description: "<p>Intrusion.</p>" }

    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_not point.reload.description?
  end

  test "pas de N+1 : dix points décrits ne coûtent pas dix requêtes de plus" do
    10.times { |i| create!(kind: "point", title: "Point #{i}", position: i, description: "<p>Contexte #{i}.</p>") }

    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    departure = count_queries do
      get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    end

    5.times { |i| create!(kind: "point", title: "Encore #{i}", position: 20 + i, description: "<p>Encore #{i}.</p>") }
    after = count_queries do
      get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_organizer
    end

    assert_response :success
    assert_equal 15, JSON.parse(response.body)["agenda_items"].size
    assert_equal departure, after,
                 "cinq points décrits de plus ne doivent coûter AUCUNE requête de plus (#{departure} → #{after})"
  end

  test "l'OpenAPI SERVI mentionne le descriptif sur POST et PATCH" do
    get "/api/v1/openapi", headers: @auth_organizer
    assert_response :success
    paths = JSON.parse(response.body)["paths"]
    assert_match(/description/, paths.dig("/recordings/{recording_id}/agenda_items", "post", "summary"))
    assert_match(/description/, paths.dig("/recordings/{recording_id}/agenda_items/{id}", "patch", "summary"))
  end

  private

  # Les requêtes réellement jouées, hors bruit (schéma, transactions, cache) —
  # le patron de `assigned_by_me_test`, faute d'`assert_queries_count` maison.
  def count_queries
    n = 0
    probe = ->(_, _, _, _, charge) { n += 1 unless charge[:name].to_s.in?(%w[SCHEMA TRANSACTION CACHE]) }
    ActiveSupport::Notifications.subscribed(probe, "sql.active_record") { yield }
    n
  end
end
