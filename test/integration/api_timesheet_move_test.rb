require "test_helper"

# Ménage des heures (demande Michael 2026-10-23) — DÉPLACER une ligne d'heures
# vers le bon projet par l'API. `PATCH /recordings/:id/move` répondait
# `not_movable` : une ligne n'a pas de parent, donc pas d'outil où atterrir.
# Elle a maintenant son propre geste (`Timesheet#deplacer_vers!`), réservé aux
# admins du hub et journalisé.
class ApiTimesheetMoveTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: 'admin').raw_token}" }
    @depart = Project.create!(hub: @hub, name: "Mauvais projet", kind: "circle", creator: @admin,
                              time_tracking_enabled: true)
    @cible = Project.create!(hub: @hub, name: "Bon projet", kind: "circle", creator: @admin,
                             time_tracking_enabled: true)
    @ligne = Timesheet.compose_for!(project: @depart, creator: @membre,
                                    sheet: Timesheet.new(user: @membre, worked_on: Date.current, hours: 3))
  end

  def deplacer!(vers: @cible, headers: @auth)
    patch "/api/v1/recordings/#{@ligne.id}/move", params: { target_project_id: vers.id }, headers: headers, as: :json
  end

  def code = JSON.parse(response.body).dig("error", "code")

  test "un admin déplace la ligne, ses commentaires suivent, et le geste est journalisé" do
    commentaire = @ligne.comment!(creator: @admin, body: "<div>Pas le bon projet</div>")

    assert_difference -> { Event.where(target: @ligne, action: "moved").count }, 1 do
      deplacer!
    end

    assert_response :success
    assert_equal @cible.id, @ligne.reload.bucket_id
    assert_equal @cible.id, commentaire.reload.bucket_id
    event = Event.where(target: @ligne, action: "moved").last
    assert_equal @admin, event.actor
    assert_equal @cible.id, event.bucket_id
    assert_equal({ "from_project_id" => @depart.id, "from_project" => "Mauvais projet",
                   "to_project_id" => @cible.id, "to_project" => "Bon projet" }, event.details)
  end

  test "un projet archivé reste une destination : le ménage porte sur l'historique" do
    @cible.update_columns(status: "archived")
    deplacer!
    assert_response :success
    assert_equal @cible.id, @ligne.reload.bucket_id
  end

  test "un membre non admin est refusé" do
    @depart.project_memberships.create!(user: @membre)
    @cible.project_memberships.create!(user: @membre)
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "membre")
    deplacer!(headers: { "Authorization" => "Bearer #{jeton.raw_token}" })
    assert_response :forbidden
    assert_equal "admins_only", code
    assert_equal @depart.id, @ligne.reload.bucket_id
  end

  test "une ligne reprise dans une note de frais ne bouge pas : sa ventilation la tient" do
    @ligne.recordable.update!(kilometers: 30, mileage_claim: MileageClaim.create!(
      hub: @hub, user: @membre, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))
    deplacer!
    assert_response :unprocessable_content
    assert_equal "mileage_claim_locked", code
    assert_equal @depart.id, @ligne.reload.bucket_id
  end

  test "un projet sans suivi du temps est refusé" do
    @cible.update!(time_tracking_enabled: false)
    deplacer!
    assert_response :unprocessable_content
    assert_equal "time_tracking_disabled", code
  end

  test "un projet d'un autre hub est introuvable" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @admin,
                               time_tracking_enabled: true)
    deplacer!(vers: ailleurs)
    assert_response :not_found
    assert_equal @depart.id, @ligne.reload.bucket_id
  end

  test "une ligne sortie d'une réunion s'en détache en changeant de projet" do
    agenda = @depart.install_tool!(kind: "schedule", name: "Agenda", creator: @admin).root_recording
    reunion = Recording.compose!(bucket: @depart, creator: @admin, parent: agenda, title: "CA",
                                 recordable: ScheduleEntry.new(starts_at: 1.day.ago, ends_at: 1.day.ago + 1.hour))
    @ligne.recordable.update_columns(schedule_entry_id: reunion.recordable.id)

    deplacer!
    assert_response :success
    assert_nil @ligne.recordable.reload.schedule_entry_id
  end

  test "le modèle refuse aussi hors API : la garde vit au modèle" do
    assert_raises(Timesheet::DeplacementRefuse) { @ligne.recordable.deplacer_vers!(@cible, par: @membre) }
    assert_equal @depart.id, @ligne.reload.bucket_id
  end
end
