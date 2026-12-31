require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 4 : la vie d'une mission. Les
# nouvelles, la pause, « Je continue », le relais, le retrait par un admin
# (motif privé) et la mission accomplie.
class MissionLifeTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @admin.update!(name: "Michael Brasseur")
    @hero = members(:two_member)
    @hero.update!(name: "Mohammad Ali")
    @project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @project.project_memberships.create!(user: users(:two))
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, duration_kind: "role",
                               hours_envelope: 4, project: @project, referent: @admin, status: "filled")
    @assignment = @mission.assignments.create!(member: @hero, assigned_by: @admin)
    @assignment.accept!
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "un Hero donne des nouvelles ; un simple membre ne le peut pas" do
    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-update-form]"
    post "/my/missions/#{@mission.id}/updates", params: { body: "<p>Vingt sachets triés ce mois-ci.</p>",
                                                          photo: fixture_file_upload("avatar.png", "image/png") }
    update = @mission.updates.sole
    assert_equal [ @hero, Date.current.beginning_of_month ], [ update.author, update.month ]
    assert update.photo.attached?
    follow_redirect!
    assert_select "[data-testid=mission-update-body-text]", text: /Vingt sachets/

    post "/my/missions/#{@mission.id}/updates", params: { body: "<p></p>" }
    assert_equal 1, @mission.updates.count, "une nouvelle vide ne passe pas"

    @assignment.end!(kind: "handover")
    post "/my/missions/#{@mission.id}/updates", params: { body: "<p>Encore moi</p>" }
    assert_response :not_found
  end

  test "la pause, puis la reprise ; une pause au-delà de trois mois est refusée" do
    sign_in_portal(@hero)
    post "/my/missions/#{@mission.id}/pause", params: { until: (Date.current + 4.months).iso8601 }
    assert_nil @assignment.reload.paused_until
    post "/my/missions/#{@mission.id}/pause", params: { until: (Date.current + 1.month).iso8601 }
    assert @assignment.reload.paused?
    follow_redirect!
    assert_select "[data-testid=mission-paused]"
    delete "/my/missions/#{@mission.id}/pause"
    assert_not @assignment.reload.paused?
  end

  test "passer le relais rouvre la place, retire l'accès au projet et prévient le référent" do
    sign_in_portal(@hero)
    assert_enqueued_email_with MissionMailer, :handover, args: ->(args) { args.first == @assignment } do
      post "/my/missions/#{@mission.id}/handover", params: { handover_note: "Le carnet est sur l'étagère du haut." }
    end
    @assignment.reload
    assert_equal [ "ended", "handover" ], [ @assignment.status, @assignment.end_kind ]
    assert_equal "open", @mission.reload.status
    assert_not @project.project_memberships.exists?(user: users(:two))
    follow_redirect!
    assert_select "[data-testid=mission-past-hero]", text: /Mohammad Ali\s+a passé le relais/
  end

  test "un admin retire un Hero : le motif reste entre admins" do
    sign_in_portal(@admin)
    post "/my/missions/#{@mission.id}/assignments/#{@assignment.id}/remove", params: { reason: "Plus de nouvelles depuis l'été" }
    assert_equal "removed", @assignment.reload.end_kind
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-removal-reason]", text: /Plus de nouvelles/

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-past-hero]", text: /a passé le relais/
    assert_select "[data-testid=mission-removal-reason]", count: 0
  end

  test "un membre ne retire personne et ne déclare rien accompli" do
    sign_in_portal(@hero)
    post "/my/missions/#{@mission.id}/assignments/#{@assignment.id}/remove"
    assert_response :not_found
    post "/my/missions/#{@mission.id}/complete"
    assert_response :not_found
  end

  test "mission accomplie : chaque Hero reçoit un merci, la page le dit" do
    sign_in_portal(@admin)
    assert_enqueued_email_with MissionMailer, :accomplished, args: ->(args) { args.first == @assignment } do
      post "/my/missions/#{@mission.id}/complete"
    end
    assert @mission.reload.completed?
    assert_equal "completed", @assignment.reload.end_kind
    follow_redirect!
    assert_select "[data-testid=mission-accomplished]", text: /Merci à Mohammad/
    assert_select "[data-testid=mission-complete]", count: 0
  end

  test "à six mois, « Je continue »" do
    @assignment.update!(engagement_accepted_at: 7.months.ago)
    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-renewal]"
    post "/my/missions/#{@mission.id}/renew"
    assert_not @assignment.reload.renewal_due?
  end
end
