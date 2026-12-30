require "test_helper"

# 2026-11-27 — l'inscription publique à un événement, par jeton.
class ApiEventRegistrationsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
    token = ApiToken.create!(user: @user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    @auth = { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "ouvrir, configurer, lister les inscriptions, pointer et désinscrire" do
    post "/api/v1/event_registration_forms", params: { recording_id: @recording.id }, headers: @auth
    assert_response :created
    id = json.dig("event_registration_form", "id")
    assert json.dig("event_registration_form", "open")

    post "/api/v1/event_registration_forms", params: { recording_id: @recording.id }, headers: @auth
    assert_response :ok

    patch "/api/v1/event_registration_forms/#{id}", headers: @auth, as: :json, params: {
      title: "Plantons ensemble", fields: [ { kind: "dropdown", label: "Repas", options: "Végé\nOmni", required: true } ]
    }
    assert_response :success
    assert_equal "Repas", json.dig("event_registration_form", "fields", 0, "label")

    form = EventRegistrationForm.find(id)
    fid = form.fields.first["id"]
    reg = form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org", answers: { fid => "Végé" })

    get "/api/v1/event_registrations", params: { recording_id: @recording.id }, headers: @auth
    assert_response :success
    assert_equal({ "Repas" => "Végé" }, json["event_registrations"].first["answers"])

    patch "/api/v1/event_registrations/#{reg.id}", params: { checked_in: true }, headers: @auth
    assert reg.reload.checked_in?
    patch "/api/v1/event_registrations/#{reg.id}", params: { attendance: "excused" }, headers: @auth
    assert_response :success
    assert reg.reload.excused?
    refute reg.checked_in?
    patch "/api/v1/event_registrations/#{reg.id}", params: { attendance: "ailleurs" }, headers: @auth
    assert_response :unprocessable_entity
    patch "/api/v1/event_registrations/#{reg.id}", params: { cancelled: true }, headers: @auth
    assert reg.reload.cancelled?
  end

  test "un événement d'un projet fermé reste invisible" do
    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @user, access: "invite_only")
    schedule = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    other = Recording.compose!(bucket: closed, creator: @user, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 3.days.from_now), title: "Secret")
    form = other.recordable.create_registration_form!(enabled: true)
    token = ApiToken.create!(user: users(:two), hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    get "/api/v1/event_registration_forms/#{form.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :not_found
  end
end
