require "test_helper"

# v2, deux écrans personnels des Food Forest Heroes, jumeaux des écrans My
# Semisto `MissionProposalsController#new` / `#create` (« Proposer une
# mission ») et `HeroProfileController` (« Mon positionnement »). Ce que ce banc
# gèle :
# - proposer : l'idée part en « Proposée » dans un de MES hubs (un autre hub
#   retombe sur le premier), les admins sont prévenus, un titre manquant est
#   refusé avec son champ ; refusé en prise d'identité, formulaire compris ;
# - se positionner : le questionnaire relu tel quel, trois chantiers au plus
#   (rien n'est écrit au-delà), les alertes ne changent que si on les envoie ;
#   en prise d'identité il se lit sans s'écrire ;
# - réservé aux membres de l'association ; même origine exigée pour écrire.
# Personnes fictives.
class ApiMyMissionsWritingTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @member = @user.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    sign_in_as @user
  end

  def json = JSON.parse(response.body)

  def impersonate!
    admin = users(:one)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
  end

  test "le formulaire d'idée : les chantiers et les durées de la v1" do
    get "/api/v1/my/missions/proposal"
    assert_response :success
    f = json["member_mission_proposal"]
    assert_equal Mission::CATEGORIES, f["chantiers"].map { _1["cle"] }
    assert_equal "Semisto Experience", f["chantiers"].find { _1["cle"] == "experience" }["libelle"]
    assert_equal %w[one_off role], f["durees"].map { _1["cle"] }
    assert_equal Mission.hub_ids_for(@member).size > 1, f["hubs"].any?
  end

  test "proposer une idée : « Proposée », dans mon hub, et les admins prévenus" do
    other = Hub.create!(name: "Hub d'ailleurs", slug: "ailleurs-#{SecureRandom.hex(3)}")
    assert_difference -> { Mission.count }, 1 do
      assert_enqueued_emails 1 do
        post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json,
             params: { title: "  Atelier de greffe  ", description: "<p>Au printemps</p>", category: "academy_logistics", duration_kind: "one_off", hub_id: other.id }
      end
    end
    assert_response :created
    mission = Mission.find(json["id"])
    assert_equal [ "proposed", @member, "academy_logistics", "one_off" ], [ mission.status, mission.created_by, mission.category, mission.duration_kind ]
    assert_includes Mission.hub_ids_for(@member), mission.hub_id, "un hub qui n'est pas le mien retombe sur le mien"
    assert_equal "Au printemps", mission.description.to_plain_text
    assert_equal "/app/member/missions/#{mission.id}", json["lien"]
    assert_equal I18n.t("missions.proposals.created"), json["notice"]
  end

  test "proposer sans chantier (category nil, comme l'envoie l'écran) : 201" do
    assert_difference -> { Mission.count }, 1 do
      post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: "Idée libre", category: nil, duration_kind: "one_off" }
    end
    assert_response :created
    assert_nil Mission.find(json["id"]).category
  end

  test "proposer sans titre, ou avec un chantier inconnu : 422 avec le champ, rien n'est créé" do
    assert_no_difference -> { Mission.count } do
      post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: " ", duration_kind: "one_off" }
      assert_response :unprocessable_content
      assert_equal "title", json.dig("error", "field")

      post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: "Idée", category: "pirate", duration_kind: "one_off" }
      assert_equal "category", json.dig("error", "field")

      post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: { x: 1 } }
      assert_response :unprocessable_content
    end
  end

  test "proposer : même origine exigée pour la session" do
    assert_no_difference -> { Mission.count } do
      post "/api/v1/my/missions/proposals", as: :json, params: { title: "Sans origine", duration_kind: "one_off" }
    end
    assert_response :forbidden
  end

  test "se positionner sans avoir tout répondu (path, time, duration nil) : 200" do
    patch "/api/v1/my/missions/positioning", headers: ORIGINE, as: :json, params: { path: nil, time: nil, duration: nil, chantiers: %w[kids] }
    assert_response :success
    p = json["member_positioning"]
    assert_equal [ nil, nil, nil, %w[kids] ], p.values_at("path", "time", "duration", "chantiers")
  end

  test "se positionner : relu tel quel ; au-delà de trois chantiers, rien n'est écrit" do
    patch "/api/v1/my/missions/positioning", headers: ORIGINE, as: :json,
          params: { path: "practicing", chantiers: %w[kids experience], time: "two_four_week", duration: "one_off", location: "  Namur ", message: "Bonjour", hero_alerts: true }
    assert_response :success
    p = json["member_positioning"]
    assert_equal [ "practicing", %w[kids experience], "two_four_week", "one_off", "Namur", "Bonjour", true ],
                 p.values_at("path", "chantiers", "time", "duration", "location", "message", "hero_alerts")
    assert_equal "/app/member/missions", json["lien"]
    assert_equal I18n.t("missions.positioning.saved"), json["notice"]
    assert @member.reload.hero_alerts?

    patch "/api/v1/my/missions/positioning", headers: ORIGINE, as: :json, params: { path: "discovering", chantiers: %w[kids experience communication transversal] }
    assert_response :unprocessable_content
    assert_equal [ "too_many_chantiers", "chantiers" ], json["error"].values_at("code", "field")
    assert_equal "practicing", HeroProfile.new(@member.reload).path, "rien n'est écrit"

    patch "/api/v1/my/missions/positioning", headers: ORIGINE, as: :json, params: { path: "discovering", chantiers: %w[kids] }
    assert_response :success
    assert @member.reload.hero_alerts?, "les alertes ne changent que si on les envoie"
    assert_equal "", json.dig("member_positioning", "location"), "un champ absent s'efface, comme le formulaire v1"

    get "/api/v1/my/missions/positioning"
    choice = json.dig("member_positioning", "choix")
    assert_equal HeroProfile::CHANTIERS, choice["chantiers"].map { _1["cle"] }
    assert_equal "Je découvre", choice["paths"].first["libelle"]
    assert_equal 3, json.dig("member_positioning", "max_chantiers")
    assert_equal I18n.t("missions.positioning.chantiers.label"), json.dig("member_positioning", "textes", "chantiers_label")
    assert_equal I18n.t("missions.positioning.submit"), json.dig("member_positioning", "textes", "submit")
  end

  test "en prise d'identité : proposer est refusé, le positionnement se lit sans s'écrire" do
    impersonate!
    get "/api/v1/my/missions/proposal"
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert_no_difference -> { Mission.count } do
      post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: "En son nom", duration_kind: "one_off" }
    end
    assert_response :forbidden

    get "/api/v1/my/missions/positioning"
    assert_response :success
    assert json.dig("member_positioning", "lecture_seule")
    patch "/api/v1/my/missions/positioning", headers: ORIGINE, as: :json, params: { path: "professional", chantiers: [] }
    assert_response :forbidden
    assert_nil HeroProfile.new(@member.reload).path
  end

  test "réservé aux membres de l'association" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/missions/positioning"
    assert_response :forbidden
    assert_equal "not_a_member", json.dig("error", "code")
    post "/api/v1/my/missions/proposals", headers: ORIGINE, as: :json, params: { title: "Idée", duration_kind: "one_off" }
    assert_response :forbidden
  end
end
