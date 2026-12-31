require "test_helper"

# 2026-12-01 (Michael) — « Cécile s'est inscrite à des missions, mais je n'ai pas
# été notifié. Par défaut, le référent doit être moi sur toutes les missions. »
# Un « Ça m'intéresse » ne prévenait personne, et la plupart des missions
# n'avaient pas de référent. Le hub nomme maintenant un référent par défaut, et
# le référent reçoit un e-mail à chaque main levée.
class MissionReferentTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member) # admin de Wallonie
    @admin.update!(name: "Michael Brasseur")
    @member = members(:two_member)
    @member.update!(name: "Cécile Brunel")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def mission!(**attrs)
    Mission.create!({ hub: @hub, title: "Co-organiser le Semisto Fest", places: 2, category: "transversal",
                      duration_kind: "one_off", status: "open" }.merge(attrs))
  end

  test "une mission publiée sans référent reçoit le référent par défaut du hub" do
    assert_nil mission!.referent
    Mission.set_default_referent!(@hub, @admin)
    assert_equal @admin, mission!(title: "Tenir la grainothèque").referent
    other = mission!(title: "Filmer en drone", referent: @member)
    assert_equal @member, other.referent
  end

  test "une idée proposée n'a pas de référent, elle le reçoit quand elle est validée" do
    Mission.set_default_referent!(@hub, @admin)
    idea = mission!(status: "proposed", proposed_at: Time.current, created_by: @member)
    assert_nil idea.referent
    idea.update!(status: "open")
    assert_equal @admin, idea.reload.referent
  end

  test "le formulaire propose le référent par défaut, et la case le nomme" do
    memberships(:one_catalunya).delete # Admin d'un seul hub : aucun à choisir.
    sign_in_portal(@admin)
    get "/my/missions/new"
    assert_select "[data-testid=mission-default-referent-input]:not([checked])"

    post "/my/missions", params: { mission: { rows_sent: "1", title: "Tenir la grainothèque", category: "nursery_school",
                                              status: "open", duration_kind: "role", places: "2", location_kind: "on_site",
                                              referent_id: @admin.id.to_s, default_referent: "1" } }
    assert_equal @admin, Mission.default_referent_for(@hub.reload)

    get "/my/missions/new"
    assert_select "[data-testid=mission-referent-hint]", text: /Michael Brasseur, le référent par défaut du hub/
    assert_select "[data-testid=mission-default-referent-input][checked]"
  end

  test "« Ça m'intéresse » : le référent reçoit un e-mail avec le petit mot" do
    mission = mission!(referent: @admin)
    sign_in_portal(@member)
    assert_enqueued_email_with MissionMailer, :interest, args: ->(args) { args.first.member == @member } do
      post "/my/missions/#{mission.id}/interest", params: { note: "J'aime accueillir les gens." }
    end

    mail = MissionMailer.interest(mission.interests.first)
    assert_equal [ @admin.email ], mail.to
    assert_match "Cécile Brunel", mail.subject
    assert_match "J'aime accueillir les gens.", mail.text_part.body.to_s

    # Corriger son mot ne renvoie rien.
    assert_no_enqueued_emails do
      post "/my/missions/#{mission.id}/interest", params: { note: "Le samedi." }
    end
  end

  test "sans référent, ce sont les admins du hub ; le référent qui lève la main ne s'écrit pas" do
    mission = mission!
    MissionInterest.create!(mission: mission, member: @member)
    assert_equal User.joins(:memberships).where(memberships: { hub_id: @hub.id, role: "admin" })
                     .where.not(email_address: [ nil, "" ]).pluck(:email_address).sort,
                 MissionMailer.interest(mission.interests.first).to.sort

    own = mission!(title: "Tenir la grainothèque", referent: @admin)
    assert_no_enqueued_emails { MissionInterest.create!(mission: own, member: @admin) }
  end

  test "l'API prévient aussi le référent, et default_referent nomme celui du hub" do
    mission = mission!
    token = ApiToken.create!(user: users(:one), hub: @hub, name: "cli-referent")
    headers = { "Authorization" => "Bearer #{token.raw_token}" }
    patch "/api/v1/missions/#{mission.id}", params: { referent_id: @admin.id, default_referent: true }, headers: headers
    assert_response :success
    assert_equal @admin, Mission.default_referent_for(@hub.reload)

    token2 = ApiToken.create!(user: users(:two), hub: @hub, name: "cli-cécile")
    assert_enqueued_email_with MissionMailer, :interest, args: ->(args) { args.first.mission_id == mission.id } do
      post "/api/v1/missions/#{mission.id}/interest", params: { note: "Partante" },
                                                      headers: { "Authorization" => "Bearer #{token2.raw_token}" }
    end
    assert_response :success
  end
end
