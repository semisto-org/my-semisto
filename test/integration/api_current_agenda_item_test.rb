require "test_helper"

# Phase 12 T3 (ISC-828/822) — le point courant PAR L'API : PATCH le pose,
# DELETE le libère, et la garde du MODÈLE (organisateurs, réunion en cours) est
# TRADUITE — 403 organizers_only pour un jeton de non-organisateur, 409 hors
# réunion — jamais réécrite. Le serializer de l'événement expose l'état
# (current_agenda_item_id/_since) et les présents réels (attendees).
class ApiCurrentAgendaItemTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    Current.user = @organizer
    @weather = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    Current.user = nil
    @auth_organizer = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: "cli-orga").raw_token}" }
    @auth_reader = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: "cli-lecteur").raw_token}" }
  end

  test "l'organisateur pose puis libère le point courant ; le serializer suit" do
    @entry.start_meeting!(@organizer)

    patch "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_organizer,
          params: { agenda_item_id: @weather.id }
    assert_response :success
    body = JSON.parse(response.body)["current_agenda_item"]
    assert_equal @weather.id, body["current_agenda_item_id"]
    assert_not_nil body["current_agenda_item_since"]

    # ISC-822 — l'état se relit sur le recording lui-même.
    get "/api/v1/recordings/#{@recording.id}", headers: @auth_organizer
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal @weather.id, event["current_agenda_item_id"]
    assert_not_nil event["current_agenda_item_since"]

    delete "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_organizer
    assert_response :success
    assert_nil @entry.reload.current_agenda_item_id
  end

  test "un jeton de NON-organisateur est refusé en 403 organizers_only — la garde du modèle traduite" do
    @entry.start_meeting!(@organizer)

    patch "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_reader,
          params: { agenda_item_id: @weather.id }
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_nil @entry.reload.current_agenda_item_id

    delete "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_reader
    assert_response :forbidden
  end

  test "hors réunion : 409 meeting_wrong_state — l'avancement n'existe que pendant" do
    patch "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_organizer,
          params: { agenda_item_id: @weather.id }
    assert_response :conflict
    assert_equal "meeting_wrong_state", JSON.parse(response.body).dig("error", "code")
  end

  test "un point d'un autre événement est un 404 — l'isolation ne se contourne pas" do
    @entry.start_meeting!(@organizer)
    other = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 30.days.from_now),
                               title: "Autre réunion")
    other.recordable.designate_organizers!([ @organizer.id ])
    Current.user = @organizer
    intruder = other.recordable.agenda_items.create!(kind: "point", title: "Intrus", position: 0)
    Current.user = nil

    patch "/api/v1/recordings/#{@recording.id}/current_agenda_item", headers: @auth_organizer,
          params: { agenda_item_id: intruder.id }
    assert_response :not_found
    assert_nil @entry.reload.current_agenda_item_id
  end

  test "les présents réels se lisent dans event.attendees" do
    @entry.start_meeting!(@organizer)
    @entry.touch_presence!(@lecteur)
    @entry.end_meeting!(@organizer)

    get "/api/v1/recordings/#{@recording.id}", headers: @auth_organizer
    attendees = JSON.parse(response.body).dig("recording", "event", "attendees")
    assert_equal [ @lecteur.id ], attendees.map { |a| a["id"] }
    assert_equal [ @lecteur.display_name ], attendees.map { |a| a["name"] }
  end
end
