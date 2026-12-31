require "test_helper"

# ISC-1045 (#1161) — ANNULER un événement PAR L'API, et le rétablir.
#
# Parité de geste avec l'écran, par construction : la légalité, la trace
# d'activité et les notifications vivent au MODÈLE, et l'API ne fait que les
# traduire. Ce banc tient les codes (401 / 403 / 404 / 422), la lecture du bloc
# `event`, et surtout le refus de la PORTE DÉROBÉE — poser `cancelled_at` par un
# PATCH d'attribut contournerait les trois.
class ApiEventCancellationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 3.days.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @auth = auth(@user, %w[projecto])
  end

  def auth(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "POST cancel annule, avec son motif, et le bloc event le relit" do
    post "/api/v1/recordings/#{@recording.id}/cancel", params: { reason: "Reporté au 12 octobre" }, headers: @auth
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal true, event["cancelled"]
    assert_equal "Reporté au 12 octobre", event["cancellation_reason"]
    assert_equal @user.id, event.dig("cancelled_by", "id")
    assert event["cancelled_at"].present?
    assert @entry.reload.cancelled?
  end

  test "DELETE cancel rétablit, et le bloc event redevient muet" do
    @entry.cancel!(@user, reason: "Reporté")
    delete "/api/v1/recordings/#{@recording.id}/cancel", headers: @auth
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal false, event["cancelled"]
    assert_nil event["cancelled_at"]
    assert_nil event["cancelled_by"]
    assert_nil event["cancellation_reason"]
  end

  test "sans jeton : 401" do
    post "/api/v1/recordings/#{@recording.id}/cancel"
    assert_response :unauthorized
    assert_not @entry.reload.cancelled?
  end

  test "sans le scope projecto : 403" do
    post "/api/v1/recordings/#{@recording.id}/cancel", headers: auth(@user, %w[planto])
    assert_response :forbidden
    assert_not @entry.reload.cancelled?
  end

  # ISC-4 — l'isolation ne se délègue pas au jeton.
  test "un événement d'un AUTRE hub : 404, et rien ne bouge" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Fora", kind: "circle", creator: @user)
    agenda = other_project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    elsewhere = Recording.compose!(bucket: other_project, creator: @user, parent: agenda,
                                  recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Ailleurs")

    post "/api/v1/recordings/#{elsewhere.id}/cancel", headers: @auth
    assert_response :not_found
    assert_not elsewhere.recordable.reload.cancelled?
  end

  test "sur un recordable qui n'est PAS un événement : 422 schedule_entry_only" do
    board = @project.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new(body: "Salut"), title: "Salut")
    post "/api/v1/recordings/#{message.id}/cancel", headers: @auth
    assert_response :unprocessable_content
    assert_equal "schedule_entry_only", JSON.parse(response.body).dig("error", "code")
  end

  test "une réunion EN COURS : 422 meeting_state, avec la raison du modèle" do
    @entry.update!(starts_at: 1.hour.ago)
    @entry.designate_organizers!([ @user.id ])
    @entry.start_meeting!(@user)

    post "/api/v1/recordings/#{@recording.id}/cancel", headers: @auth
    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "meeting_state", body.dig("error", "code")
    assert_match(/en cours/, body.dig("error", "reason").to_s)
    assert_not @entry.reload.cancelled?
  end

  test "un PARENT DE SÉRIE : 422 meeting_state — on annule une occurrence" do
    series = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 4.days.from_now,
                                                             recurrence: "weekly", recurrence_role: "series"),
                               title: "Point hebdo")
    post "/api/v1/recordings/#{series.id}/cancel", headers: @auth
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH refuse `cancelled_at` en attribut brut : 422 use_cancel — une seule porte" do
    patch "/api/v1/recordings/#{@recording.id}", params: { cancelled_at: Time.current.iso8601 }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "use_cancel", JSON.parse(response.body).dig("error", "code")
    assert_not @entry.reload.cancelled?

    patch "/api/v1/recordings/#{@recording.id}", params: { cancellation_reason: "forgé" }, headers: @auth
    assert_response :unprocessable_content
    assert_nil @entry.reload.cancellation_reason
  end

  test "l'OpenAPI servi documente les deux portes" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    path = JSON.parse(response.body).dig("paths", "/recordings/{id}/cancel")
    assert path.present?, "la route cancel manque du spec servi"
    assert path.key?("post")
    assert path.key?("delete")
  end
end
