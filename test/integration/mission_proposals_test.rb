require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 5 : un membre propose une mission,
# les autres la soutiennent d'un « +1 », un admin la valide ou la classe.
class MissionProposalsTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @admin.update!(name: "Michael Brasseur")
    @member = members(:two_member)
    @member.update!(name: "Mohammad Ali")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def propose!
    sign_in_portal(@member)
    post "/my/missions/proposals", params: { mission: { title: "Atelier de greffe au printemps", description: "<p>Greffer des pommiers</p>",
                                                        category: "academy_logistics", duration_kind: "one_off", status: "open" } }
    Mission.find_by!(title: "Atelier de greffe au printemps")
  end

  test "un membre propose : l'idée est publiée en « proposée », les admins sont prévenus" do
    sign_in_portal(@member)
    get "/my/missions/propose"
    assert_select "[data-testid=proposal-form]"
    mission = nil
    assert_enqueued_email_with MissionMailer, :proposal, args: ->(args) { args.first.title == "Atelier de greffe au printemps" } do
      mission = propose!
    end
    assert_equal [ "proposed", @member, @hub.id ], [ mission.status, mission.created_by, mission.hub_id ], "le statut ne se choisit pas"
    get "/my/missions"
    assert_select "[data-testid=mission-proposal]", text: /Atelier de greffe/
    get "/my/missions/#{mission.id}"
    assert_response :success
    assert_select "[data-testid=mission-proposal-card]"
    assert_select "[data-testid=mission-vote]", { count: 0 }, "on ne soutient pas sa propre idée"
    assert_select "[data-testid=mission-interest]", count: 0
  end

  test "un autre membre soutient l'idée d'un « +1 », puis le retire" do
    mission = propose!
    sign_in_portal(@admin)
    post "/my/missions/#{mission.id}/vote", params: { from: "list" }
    assert_redirected_to "/my/missions#idees"
    assert_equal [ @admin ], mission.votes.map(&:member)
    post "/my/missions/#{mission.id}/vote"
    assert_equal 1, mission.votes.count
    delete "/my/missions/#{mission.id}/vote"
    assert_equal 0, mission.votes.count

    sign_in_portal(@member)
    post "/my/missions/#{mission.id}/vote"
    assert_equal 0, mission.votes.count
  end

  test "un admin valide : elle devient à pourvoir, la personne est prévenue" do
    mission = propose!
    sign_in_portal(@member)
    post "/my/missions/#{mission.id}/accept"
    assert_response :not_found

    sign_in_portal(@admin)
    assert_enqueued_email_with MissionMailer, :proposal_accepted, args: [ mission ] do
      post "/my/missions/#{mission.id}/accept", params: { note: "Super idée !" }
    end
    assert_redirected_to "/my/missions/#{mission.id}/edit"
    assert_equal [ "open", "Super idée !" ], [ mission.reload.status, mission.decision_note ]
  end

  test "un admin classe avec un mot : seuls la personne et les admins le lisent" do
    mission = propose!
    sign_in_portal(@admin)
    assert_enqueued_email_with MissionMailer, :proposal_declined, args: [ mission ] do
      post "/my/missions/#{mission.id}/decline", params: { note: "Pas cette saison" }
    end
    assert mission.reload.archived?
    sign_in_portal(@member)
    get "/my/missions/#{mission.id}"
    assert_response :not_found, "une idée classée ne se lit plus par les membres"
  end
end
