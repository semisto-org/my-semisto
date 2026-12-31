require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 2 : confier une mission, accepter son
# engagement, relier le projet, « Qui a semé » et le ok du référent.
class MissionTeamTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @admin.update!(name: "Michael Brasseur")
    @hero = members(:two_member)
    @hero.update!(name: "Mohammad Ali")
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, duration_kind: "role", hours_envelope: 4)
    @mission.interests.create!(member: @hero, note: "Partant")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "l'admin crée le projet, confie la mission ; le membre accepte son engagement et reçoit son kit" do
    sign_in_portal(@admin)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-assign-form]"
    assert_select "[data-testid=mission-assign-fallback] option", text: "Mohammad Ali"

    post "/my/missions/#{@mission.id}/project", params: { create: "1" }
    project = @mission.reload.project
    assert_equal [ "Tenir la grainothèque", @hub ], [ project.name, project.hub ]

    assert_enqueued_email_with MissionMailer, :assigned, args: ->(args) { args.first.member == @hero } do
      post "/my/missions/#{@mission.id}/assignments", params: { member_id: @hero.id }
    end
    assignment = @mission.assignments.sole
    assert assignment.pending?
    assert_equal "filled", @mission.reload.status, "une place, prise : la mission est pourvue"
    assert project.project_memberships.exists?(user: users(:two)), "le Hero entre dans le projet pour y pointer"

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-engagement-callout]"
    get "/my/missions/#{@mission.id}/engagement"
    assert_select "[data-testid=mission-note]", text: /3 juillet 2005/
    post "/my/missions/#{@mission.id}/engagement"
    assert assignment.reload.pending?, "sans la case cochée, rien n'est accepté"
    post "/my/missions/#{@mission.id}/engagement", params: { engagement: "1" }
    assert assignment.reload.active?
    follow_redirect!
    assert_select "[data-testid=mission-kit]"
    assert_select "[data-testid=mission-hero-status]", text: /Hero depuis/
  end

  test "un membre ne confie pas de mission" do
    sign_in_portal(@hero)
    post "/my/missions/#{@mission.id}/assignments", params: { member_id: @hero.id }
    assert_response :not_found
    post "/my/missions/#{@mission.id}/project", params: { create: "1" }
    assert_response :not_found
    assert_nil @mission.reload.project
  end

  test "un appel pas encore accepté se retire" do
    assignment = @mission.assignments.create!(member: @hero)
    sign_in_portal(@admin)
    delete "/my/missions/#{@mission.id}/assignments/#{assignment.id}"
    assert_equal 0, @mission.assignments.count
  end

  test "« Qui a semé » : les prénoms pour tous, le détail pour soi et les admins, et le choix de ne pas être nommé" do
    project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission.update!(project: project)
    [ [ users(:two), 3 ], [ users(:one), 2 ] ].each do |user, hours|
      @mission.assignments.create!(member: user.member).accept!
      Recording.compose!(bucket: project, creator: user, parent: nil,
                         recordable: Timesheet.new(user: user, hours: hours, billable: false, worked_on: Date.current), title: "temps")
    end

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-total-hours]", text: "5 h"
    assert_select "[data-testid=mission-sowers]", text: /Michael et Mohammad|Mohammad et Michael/
    assert_select "[data-testid=mission-hours-row]", 1
    assert_select "[data-testid=mission-hours-row]", text: /Mohammad Ali.*3 h/m

    patch "/my/profile/heroes", params: { shown: "false" }
    assert @hero.reload.hide_from_heroes?
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-sowers]", text: "Grâce à Michael."
    assert_select "[data-testid=mission-total-hours]", text: "5 h"

    sign_in_portal(@admin)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-hours-row]", 2
  end

  test "le référent dit ok aux heures au-delà du temps prévu, et peut l'agrandir mais pas le réduire" do
    project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission.update!(project: project, referent: @hero)
    @mission.assignments.create!(member: users(:one).member).accept!
    sheet = Recording.compose!(bucket: project, creator: users(:one), parent: nil,
                               recordable: Timesheet.new(user: users(:one), hours: 6, billable: false, worked_on: Date.current), title: "temps").recordable
    flag = SemosFlag.create!(hub: @hub, timesheet: sheet, user: users(:one), kind: "mission_envelope", worked_on: sheet.worked_on, hours: 6,
                             data: { mission: @mission.title, envelope: "4", period: "" })

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-flag]", 1
    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal [ "cleared", users(:two) ], [ flag.reload.status, flag.reviewed_by ]

    patch "/my/missions/#{@mission.id}/envelope", params: { hours_envelope: "8" }
    assert_equal 8, @mission.reload.hours_envelope
    patch "/my/missions/#{@mission.id}/envelope", params: { hours_envelope: "2" }
    assert_equal 8, @mission.reload.hours_envelope
  end
  test "le référent ne dit pas ok à ses propres heures : pas de bouton, et le geste est refusé" do
    project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission.update!(project: project, referent: @hero)
    @mission.assignments.create!(member: users(:two).member).accept!
    sheet = Recording.compose!(bucket: project, creator: users(:two), parent: nil,
                               recordable: Timesheet.new(user: users(:two), hours: 6, billable: false, worked_on: Date.current), title: "temps").recordable
    flag = SemosFlag.create!(hub: @hub, timesheet: sheet, user: users(:two), kind: "mission_envelope", worked_on: sheet.worked_on, hours: 6,
                             data: { mission: @mission.title, envelope: "4", period: "" })

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-flag]", 1
    assert_select "[data-testid=mission-flag-ok]", 0
    assert_select "[data-testid=mission-flag-own]", text: I18n.t("missions.hours.own_flag")

    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal I18n.t("semos.flags.errors.own_flag").upcase_first, flash[:alert]
    assert_equal [ "pending", nil ], [ flag.reload.status, flag.reviewed_by ]

    sign_in_portal(@admin)
    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal "cleared", flag.reload.status
  end
end
