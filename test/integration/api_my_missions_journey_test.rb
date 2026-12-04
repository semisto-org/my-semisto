require "test_helper"

# v2, « Mon parcours » d'un Food Forest Hero (GET /api/v1/my/missions/journey)
# et « Ma semaine » (PATCH /api/v1/my/missions/week), jumeaux des écrans My
# Semisto `HeroJourneyController#show` et `HeroesTogetherController#week` (dont
# `HeroJourneyTest` et `HeroesTogetherTest` gardent les vues). Ce que ce banc gèle :
# - le niveau, la frise, ce qui manque pour le suivant, le compteur, les badges
#   (inscrits en ouvrant la page, une fois ; pas en prise d'identité), les
#   mercis, les missions vécues, la plus récente d'abord ;
# - « Ma semaine » : l'intention de la semaine en cours seulement, l'e-mail du
#   lundi ; refusée en prise d'identité ;
# - réservé aux membres de l'association ; sans projecto 403.
# Personnes fictives.
class ApiMyMissionsJourneyTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 11, 18, 10, 0)
    @hub = hubs(:wallonie)
    @user = users(:two)
    @member = @user.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    sign_in_as @user
  end

  teardown { travel_back }

  def json = JSON.parse(response.body)

  # Les phrases de la v1 portent des espaces insécables fines : on compare le texte.
  def texte(chaine) = chaine.to_s.gsub(/[[:space:]]/, " ")

  def live_mission!(title, accepted_at:, ended: nil)
    mission = Mission.create!(hub: @hub, title: title, places: 1)
    a = mission.assignments.create!(member: @member)
    a.update!(status: "active", engagement_accepted_at: accepted_at, started_on: accepted_at.to_date)
    a.end!(kind: ended, handover_note: "Le carnet est sur l'étagère") if ended
    a
  end

  def parcours
    get "/api/v1/my/missions/journey"
    assert_response :success
    json["member_journey"]
  end

  test "sans mission : bientôt une Graine, et ce qui manque" do
    p = parcours
    assert_equal({ "cle" => nil, "nom" => "Bientôt une Graine", "texte" => "Accepte ta première mission pour planter ta Graine." }, p["niveau"])
    assert_equal [ "Graine", "Pousse", "Jeune arbre", "Arbre", "Forêt comestible" ], p["niveaux"].map { _1["nom"] }
    assert p["niveaux"].none? { _1["atteint"] }
    assert_equal "Prochain niveau, Graine : encore 1 mission.", texte(p["prochain"])
    assert_equal 0, p.dig("compteur", "nombre")
    assert_equal [], p["missions"]
    assert_equal [ 0, MemberBadge::KEYS.size ], p["badges"].values_at("gagnes", "total")
    assert_includes p["prive"], "n'apparaît pas dans l'annuaire"
  end

  test "les missions vécues, le niveau, et les badges inscrits une fois en ouvrant la page" do
    live_mission!("Grainothèque", accepted_at: 4.months.ago, ended: "handover")
    live_mission!("Instagram", accepted_at: 1.week.ago)
    assert_difference -> { @member.member_badges.count }, 2 do
      @p = parcours
    end
    assert_no_difference -> { @member.member_badges.count } do
      parcours
    end
    assert_equal [ "pousse", "Pousse" ], @p["niveau"].values_at("cle", "nom")
    assert_equal [ true, true, false, false, false ], @p["niveaux"].map { _1["atteint"] }
    assert_equal "Prochain niveau, Jeune arbre : encore 2 mois.", texte(@p["prochain"])
    assert_equal %w[Instagram Grainothèque], @p["missions"].map { _1["titre"] }
    assert_match(/\Adepuis le /, @p["missions"].first["periode"])
    assert_match(/\Adu .* au /, @p["missions"].second["periode"])
    gagnes = @p.dig("badges", "liste").select { _1["gagne"] }
    assert_equal %w[premier_pas relais], gagnes.map { _1["cle"] }.sort
    assert_equal "Gagné le 18 novembre 2026", gagnes.first["le"]
  end

  test "les mercis reçus" do
    a = live_mission!("Grainothèque", accepted_at: 1.month.ago)
    MissionThank.create!(mission: a.mission, from_member: members(:one_member), to_member: @member, note: "Bravo")
    m = parcours["mercis"]
    assert_equal 1, m["total"]
    assert_equal "#{members(:one_member).display_name}, pour « Grainothèque »", texte(m["lignes"].sole["texte"])
    assert_equal "Bravo", m["lignes"].sole["note"]
  end

  test "ma semaine : l'intention de la semaine en cours, l'e-mail du lundi ; vide, elle s'efface" do
    patch "/api/v1/my/missions/week", headers: ORIGINE, as: :json, params: { week_intention: "  Trier les graines  ", heroes_weekly_email: true }
    assert_response :success
    assert_equal "C'est noté.", json["notice"]
    assert_equal({ "intention" => "Trier les graines", "email_du_lundi" => true }, json.dig("member_journey", "semaine"))
    assert_equal Date.current, @member.reload.week_intention_on

    travel 1.week
    assert_nil parcours.dig("semaine", "intention"), "l'intention d'une autre semaine ne se montre plus"

    patch "/api/v1/my/missions/week", headers: ORIGINE, as: :json, params: { heroes_weekly_email: false }
    assert_not @member.reload.heroes_weekly_email?
    assert_equal "Trier les graines", @member.week_intention, "seuls les champs reçus changent"
    patch "/api/v1/my/missions/week", headers: ORIGINE, as: :json, params: { week_intention: "" }
    assert_nil @member.reload.week_intention

    patch "/api/v1/my/missions/week", headers: ORIGINE, as: :json, params: { week_intention: { x: 1 } }
    assert_response :unprocessable_content
  end

  test "en prise d'identité : le parcours se lit sans inscrire de badge, ma semaine est refusée" do
    live_mission!("Grainothèque", accepted_at: 2.months.ago)
    admin = users(:one)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert_no_difference -> { MemberBadge.count } do
      assert_equal "graine", parcours.dig("niveau", "cle")
    end
    patch "/api/v1/my/missions/week", headers: ORIGINE, as: :json, params: { week_intention: "En son nom" }
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert_nil @member.reload.week_intention
  end

  test "réservé aux membres de l'association ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/missions/journey"
    assert_response :forbidden
    assert_equal "not_a_member", json.dig("error", "code")

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/missions/journey", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end
end
