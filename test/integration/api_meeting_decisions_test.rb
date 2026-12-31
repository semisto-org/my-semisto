require "test_helper"

# Les décisions d'une réunion (Michael, 2026-12-17) PAR L'API : consigner,
# corriger, retirer, sous le recording de l'événement. Ouvertes à qui écrit au
# projet, refusées à qui ne fait que le lire ; elles nourrissent la page de
# la réunion, la matière du compte rendu et le registre du type.
class ApiMeetingDecisionsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @member ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule, title: "Semisto Day 12/2026",
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 16), meeting_type: @type))
    @entry = @recording.recordable
    @auth_member = { "Authorization" => "Bearer #{ApiToken.create!(user: @member, hub: @hub, name: "cli-membre").raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}/meeting_decisions"

  test "un membre consigne, corrige puis retire une décision" do
    post base, params: { subject: "Météo en ouverture", outcome: "On la garde à chaque Semisto Day" }, headers: @auth_member, as: :json
    assert_response :created
    d = JSON.parse(response.body)["meeting_decision"]
    assert_equal "Météo en ouverture", d["subject"]
    assert_equal @member.id, d["created_by_id"]

    patch "#{base}/#{d["id"]}", params: { outcome: "On la garde, dix minutes maximum" }, headers: @auth_member, as: :json
    assert_response :success
    assert_equal "On la garde, dix minutes maximum", @entry.meeting_decisions.sole.outcome

    get base, headers: @auth_member
    assert_equal [ "Météo en ouverture" ], JSON.parse(response.body)["meeting_decisions"].map { |x| x["subject"] }

    delete "#{base}/#{d["id"]}", headers: @auth_member
    assert_response :no_content
    assert_empty @entry.meeting_decisions.reload
  end

  test "un sujet est obligatoire" do
    post base, params: { outcome: "Sans sujet" }, headers: @auth_member, as: :json
    assert_response :unprocessable_content
    assert_empty @entry.meeting_decisions
  end

  test "qui ne fait que lire le projet ne consigne rien" do
    reader = User.create!(email_address: "lecteur.decisions@exemple.org", first_name: "Lou", last_name: "Exemple", password: "password")
    Membership.create!(user: reader, hub: @hub, role: "member")
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: reader, hub: @hub, name: "cli-lecteur").raw_token}" }
    post base, params: { subject: "Forcé" }, headers: auth, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_empty @entry.meeting_decisions
  end

  test "la page de la réunion, la matière de Nova et le registre du type les reprennent" do
    Current.set(user: @organizer) do
      @entry.meeting_decisions.create!(subject: "Météo en ouverture", outcome: "On la garde", created_by: @organizer)
      @entry.update!(minutes: "<h2>Décisions</h2><ul><li>Météo en ouverture : on la garde</li><li>Stand commun au Salon</li></ul>")
    end

    sign_in_as @member
    post switch_hub_path(@hub)
    get "/api/v1/my/meetings/#{@recording.id}"
    assert_equal [ "Météo en ouverture" ], JSON.parse(response.body).dig("meeting", "decisions").map { |x| x["subject"] }

    assert_includes MeetingMaterial.new(@entry).to_s, "- Météo en ouverture : On la garde"

    register = MeetingTypeLedger.for(type: @type, viewer: @member).decisions_register.sole
    assert_equal [ "Météo en ouverture : On la garde", "Stand commun au Salon" ], register.decisions,
                 "consignées d'abord, puis celles du compte rendu qui ne les répètent pas"
  end
end
