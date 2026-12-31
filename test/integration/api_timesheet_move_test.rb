require "test_helper"

# Ménage des heures (demande Michael 2026-10-23) — DÉPLACER une ligne d'heures
# vers le bon projet par l'API. `PATCH /recordings/:id/move` répondait
# `not_movable` : une ligne n'a pas de parent, donc pas d'outil où atterrir.
# Elle a maintenant son propre geste (`Timesheet#move_to!`), réservé aux
# admins du hub et journalisé.
class ApiTimesheetMoveTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: 'admin').raw_token}" }
    @departure = Project.create!(hub: @hub, name: "Mauvais projet", kind: "circle", creator: @admin,
                              time_tracking_enabled: true)
    @target = Project.create!(hub: @hub, name: "Bon projet", kind: "circle", creator: @admin,
                             time_tracking_enabled: true)
    @row = Timesheet.compose_for!(project: @departure, creator: @member,
                                    sheet: Timesheet.new(user: @member, worked_on: Date.current, hours: 3))
  end

  def deplacer!(vers: @target, headers: @auth)
    patch "/api/v1/recordings/#{@row.id}/move", params: { target_project_id: vers.id }, headers: headers, as: :json
  end

  def code = JSON.parse(response.body).dig("error", "code")

  test "un admin déplace la ligne, ses commentaires suivent, et le geste est journalisé" do
    comment = @row.comment!(creator: @admin, body: "<div>Pas le bon projet</div>")

    assert_difference -> { Event.where(target: @row, action: "moved").count }, 1 do
      deplacer!
    end

    assert_response :success
    assert_equal @target.id, @row.reload.bucket_id
    assert_equal @target.id, comment.reload.bucket_id
    event = Event.where(target: @row, action: "moved").last
    assert_equal @admin, event.actor
    assert_equal @target.id, event.bucket_id
    assert_equal({ "from_project_id" => @departure.id, "from_project" => "Mauvais projet",
                   "to_project_id" => @target.id, "to_project" => "Bon projet" }, event.details)
  end

  test "un projet archivé reste une destination : le ménage porte sur l'historique" do
    @target.update_columns(status: "archived")
    deplacer!
    assert_response :success
    assert_equal @target.id, @row.reload.bucket_id
  end

  test "un membre non admin est refusé" do
    @departure.project_memberships.create!(user: @member)
    @target.project_memberships.create!(user: @member)
    token = ApiToken.create!(user: @member, hub: @hub, name: "membre")
    deplacer!(headers: { "Authorization" => "Bearer #{token.raw_token}" })
    assert_response :forbidden
    assert_equal "admins_only", code
    assert_equal @departure.id, @row.reload.bucket_id
  end

  test "une ligne reprise dans une note de frais ne bouge pas : sa ventilation la tient" do
    @row.recordable.update!(kilometers: 30, mileage_claim: MileageClaim.create!(
      hub: @hub, user: @member, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))
    deplacer!
    assert_response :unprocessable_content
    assert_equal "mileage_claim_locked", code
    assert_equal @departure.id, @row.reload.bucket_id
  end

  test "un projet sans suivi du temps est refusé" do
    @target.update!(time_tracking_enabled: false)
    deplacer!
    assert_response :unprocessable_content
    assert_equal "time_tracking_disabled", code
  end

  test "un projet d'un autre hub est introuvable" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @admin,
                               time_tracking_enabled: true)
    deplacer!(vers: elsewhere)
    assert_response :not_found
    assert_equal @departure.id, @row.reload.bucket_id
  end

  test "une ligne sortie d'une réunion s'en détache en changeant de projet" do
    agenda = @departure.install_tool!(kind: "schedule", name: "Agenda", creator: @admin).root_recording
    meeting = Recording.compose!(bucket: @departure, creator: @admin, parent: agenda, title: "CA",
                                 recordable: ScheduleEntry.new(starts_at: 1.day.ago, ends_at: 1.day.ago + 1.hour))
    @row.recordable.update_columns(schedule_entry_id: meeting.recordable.id)

    deplacer!
    assert_response :success
    assert_nil @row.recordable.reload.schedule_entry_id
  end

  test "le modèle refuse aussi hors API : la garde vit au modèle" do
    assert_raises(Timesheet::MoveRefused) { @row.recordable.move_to!(@target, par: @member) }
    assert_equal @departure.id, @row.reload.bucket_id
  end
end
