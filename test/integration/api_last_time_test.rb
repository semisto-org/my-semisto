require "test_helper"

# T6 Réunions (ISC-810/817/822) — « La dernière fois » PAR L'API.
#
# Le mandat d'autonomie veut que tout ce que l'écran sait, un jeton le sache.
# Ce banc tient que l'API sert le MÊME calcul (bilan par personne, seules les
# ouvertes), avec la MÊME borne d'accès (l'édition précédente est celle que le
# porteur du jeton peut voir), et que la reprise passe par la même garde de
# modèle — un id forgé repart en 403, une action soldée en 409.
class ApiLastTimeTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @juin = editer!("Semisto Day — été", 90.days.ago)
    @recording = recording_de("Semisto Day — automne", 7.days.from_now)
    @septembre = @recording.recordable
    @jeton = ApiToken.create!(user: @lecteur, hub: @hub, name: "cli-lecteur")
  end

  def recording_de(title, at_time, projet: @project, calendrier: @schedule)
    recording = Recording.compose!(bucket: projet, creator: @orga, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: at_time, meeting_type: @type),
                                   title: title)
    recording.recordable.designate_organizers!([ @orga.id ])
    recording
  end

  def editer!(...) = recording_de(...).recordable

  def action!(entry, body, owner: nil)
    entry.meeting_actions.create!(body: body, created_by: @orga, owner: owner)
  end

  def entetes = { "Authorization" => "Bearer #{@jeton.raw_token}" }

  test "GET last_time sert le bilan par personne et les seules actions ouvertes" do
    2.times { |i| action!(@juin, "Soldée #{i}", owner: @lecteur).settle! }
    open = action!(@juin, "Écrire le protocole d'accueil", owner: @lecteur)
    action!(@juin, "Sans porteur, encore ouverte")
    @juin.update!(minutes: "<ul><li>Le cursus est lancé</li></ul>")

    get "/api/v1/recordings/#{@recording.id}/last_time", headers: entetes
    assert_response :success
    body = JSON.parse(response.body)["last_time"]

    assert_equal @juin.recording.id, body["previous_recording_id"]
    # ISC-1090/1091 (#1173) — un RÉSUMÉ narratif, plus une liste de puces. Ici
    # rien n'a été écrit par Nova : c'est le repli déterministe qui parle, et il
    # le dit (`summary_by_nova` faux).
    assert_equal "Le cursus est lancé", body["summary"]
    assert_equal [ "Le cursus est lancé" ], body["summary_paragraphs"]
    assert_not body["summary_by_nova"]
    assert_nil body["highlights"], "les trois puces ont disparu de l'API comme de l'écran"
    assert_equal [ 4, 2, 2 ], [ body["total"], body["settled"], body["outstanding"] ]

    reader, orphaned = body["tallies"]
    assert_equal @lecteur.id, reader["owner_id"]
    assert_equal [ 3, 2, 1, 67 ], [ reader["total"], reader["settled"], reader["outstanding"], reader["percent"] ]
    assert_nil orphaned["owner_id"]

    # Seules les OUVERTES voyagent en clair — jamais les quatre.
    assert_equal 2, body["outstanding_actions"].size
    assert_includes body["outstanding_actions"].map { |a| a["id"] }, open.id
    assert_equal "outstanding", body["outstanding_actions"].first["state"]
  end

  test "sans édition précédente, last_time est null — l'absence est une réponse" do
    get "/api/v1/recordings/#{@juin.recording.id}/last_time", headers: entetes
    assert_response :success
    assert_nil JSON.parse(response.body)["last_time"]
  end

  test "POST carry reprend l'action et la rend idempotente" do
    source = action!(@juin, "Planifier la fête d'inauguration", owner: @orga)

    assert_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count }, 1 do
      post "/api/v1/recordings/#{@recording.id}/last_time/carry/#{source.id}", headers: entetes
    end
    assert_response :created
    resumption = JSON.parse(response.body)["meeting_action"]
    assert_equal @septembre.id, resumption["schedule_entry_id"]
    assert_equal source.id, resumption["carried_from_id"]
    assert_equal @orga.id, resumption["owner_id"]

    assert_no_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count } do
      post "/api/v1/recordings/#{@recording.id}/last_time/carry/#{source.id}", headers: entetes
    end
    assert_response :created

    # Le GET redit la même vérité : l'action ouverte est marquée reprise.
    get "/api/v1/recordings/#{@recording.id}/last_time", headers: entetes
    assert JSON.parse(response.body)["last_time"]["outstanding_actions"].first["carried"]
  end

  test "une action soldée ne se reprend pas — 409" do
    source = action!(@juin, "Recompter la caisse")
    source.settle!

    post "/api/v1/recordings/#{@recording.id}/last_time/carry/#{source.id}", headers: entetes
    assert_response :conflict
    assert_equal "already_settled", JSON.parse(response.body)["error"]["code"]
  end

  test "une action d'une réunion invisible au porteur du jeton — 403" do
    closed = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle", creator: @orga,
                            access: "invite_only")
    closed.project_memberships.create!(user: @orga)
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    secret = editer!("Semisto Day — huis clos", 10.days.ago, projet: closed, calendrier: calendar)
    hidden = action!(secret, "Ce que le porteur du jeton ne voit pas")

    # L'édition précédente VUE par le lecteur reste juin — la secrète n'existe pas pour lui.
    get "/api/v1/recordings/#{@recording.id}/last_time", headers: entetes
    assert_equal @juin.recording.id, JSON.parse(response.body)["last_time"]["previous_recording_id"]

    post "/api/v1/recordings/#{@recording.id}/last_time/carry/#{hidden.id}", headers: entetes
    assert_response :forbidden
    assert_equal "not_previous_edition", JSON.parse(response.body)["error"]["code"]
  end

  test "l'OpenAPI servi décrit les deux points d'entrée" do
    get "/api/v1/openapi.json", headers: entetes
    assert_response :success
    paths = JSON.parse(response.body)["paths"]
    assert paths.key?("/recordings/{recording_id}/last_time")
    assert paths.key?("/recordings/{recording_id}/last_time/carry/{meeting_action_id}")
  end
end
