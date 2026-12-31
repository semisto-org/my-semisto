require "test_helper"

# v2, les missions des Food Forest Heroes dans l'Espace Membre
# (GET /api/v1/my/missions, /my/missions/:id, et les gestes du membre). Ce que
# ce banc gèle, d'après la v1 (`MissionsTest`, `MissionProposalsTest`) :
# - la liste : à pourvoir, en cours, accomplies, les idées et leurs « +1 » ;
#   les archivées et les liens d'admin pour l'admin du hub seulement ;
#   recherche et chantier ; « Pour toi » tu pendant une recherche ;
# - l'isolation : ni la mission d'un autre hub, ni une archivée pour un membre ;
# - « Ça m'intéresse » et son mot (une mission à pourvoir seulement), le
#   retrait ; le « +1 » d'une idée, jamais la sienne ;
# - même origine pour écrire ; en prise d'identité, les gestes sont refusés ;
# - sans fiche : 404 ; sans adhésion : 403 ; sans session : 401 ; sans projecto : 403.
# Personnes fictives.
class ApiMyMissionsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin_user = users(:one)   # membre one_member, admin de Wallonie
    @user = users(:two)         # membre two_member, simple membre
    @member = @user.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @open = mission!(title: "Tenir la grainothèque", first_step: true)
    @open.outcomes.create!(title: "Un inventaire par mois")
    @open.interests.create!(member: @admin_user.member, note: "Je connais la grainothèque")
    @filled = mission!(title: "Accueillir Semisto Experience", status: "filled", category: "experience")
    @completed = mission!(title: "Planter la haie du verger", status: "completed")
    @archived = mission!(title: "Ancienne mission", status: "archived")
    @idea = mission!(title: "Un atelier de greffe", status: "proposed", created_by: @admin_user.member, proposed_at: 1.day.ago)
  end

  def mission!(**attrs)
    Mission.create!({ hub: @hub, title: "Mission", places: 2, category: "nursery_school", duration_kind: "role",
                      hours_envelope: 4, location: "Jardins d'ici" }.merge(attrs))
  end

  def json = JSON.parse(response.body)

  def read(params = {}, user: @user)
    sign_in_as user
    get "/api/v1/my/missions", params: params
    assert_response :success
    json["member_missions"]
  end

  def titles_of(cards) = cards.map { _1["title"] }

  test "un membre lit la liste : sections, cartes, idées ; ni archives ni liens d'admin" do
    d = read
    assert_not d["admin"]
    assert_equal [ "Tenir la grainothèque" ], titles_of(d["open"])
    assert_equal [ "Accueillir Semisto Experience" ], titles_of(d["filled"])
    assert_equal [ "Planter la haie du verger" ], titles_of(d["completed"])
    assert_equal [], d["archived"]
    assert_nil d["links"]["new"]
    assert_nil d["links"]["welcome"]
    assert_equal "/app/member/missions/propose", d["links"]["propose"]

    card = d["open"].first
    assert_equal({ "key" => "nursery_school", "label" => "Pépinière-école" }, card["category"])
    assert_equal "À pourvoir", card["status"]["label"]
    assert card["first_step"]
    assert_equal "2 places", card["places"]
    assert_equal "1 personne intéressée", card["interested"]
    assert_equal I18n.t("missions.location.on_site_at", location: "Jardins d'ici"), card["location"]
    assert_nil d["filled"].first["interested"]

    idea = d["proposals"].sole
    assert_equal "Un atelier de greffe", idea["title"]
    assert_equal({ "count" => 0, "label" => idea["vote"]["label"], "voted" => false, "can_vote" => true }, idea["vote"])
    assert_equal "en_cours", d["quest"]["state"]
    assert_equal({ "complete" => false, "missions" => [] }, d["for_you"])
    assert_equal %w[challenge feed heroes_of_month], d["week"].keys.sort
  end

  test "l'admin du hub voit les archivées et ses liens ; recherche et chantier filtrent, « Pour toi » se tait" do
    d = read(user: @admin_user)
    assert d["admin"]
    assert_equal [ "Ancienne mission" ], titles_of(d["archived"])
    assert_equal "/my/missions/new", d["links"]["new"]

    d = read({ category: "experience" })
    assert_equal "experience", d["category"]
    assert_equal [], titles_of(d["open"])
    assert_equal [ "Accueillir Semisto Experience" ], titles_of(d["filled"])
    assert_nil d["for_you"]

    d = read({ q: "grainothèque" })
    assert_equal [ "Tenir la grainothèque" ], titles_of(d["open"])
    assert_equal [], titles_of(d["filled"])

    d = read({ category: "inconnu", q: [ "x" ] })
    assert_nil d["category"]
    assert_equal "", d["q"]
  end

  test "l'isolation : pas de mission d'un autre hub ; une archivée se lit par l'admin seul" do
    elsewhere = Hub.create!(name: "Hub lointain", slug: "lointain-#{SecureRandom.hex(3)}")
    far = mission!(hub: elsewhere, title: "Mission lointaine")
    assert_not_includes titles_of(read["open"]), "Mission lointaine"

    get "/api/v1/my/missions/#{far.id}"
    assert_response :not_found
    get "/api/v1/my/missions/#{@archived.id}"
    assert_response :not_found
    get "/api/v1/my/missions/abc"
    assert_response :not_found

    sign_in_as @admin_user
    get "/api/v1/my/missions/#{@archived.id}"
    assert_response :success
    assert_not json["member_mission"]["member_visible"]
    assert json["member_mission"]["admin"]
  end

  test "une mission : détails, résultats, référent, et les mains levées" do
    @open.update!(referent: @admin_user.member, description: "<p>Accueillir les <strong>graines</strong>.</p>")
    sign_in_as @user
    get "/api/v1/my/missions/#{@open.id}"
    assert_response :success
    m = json["member_mission"]
    assert_equal "Tenir la grainothèque", m["title"]
    assert_match "<strong>graines</strong>", m["description_html"]
    assert_equal [ { "title" => "Un inventaire par mois", "achieved" => false } ], m["outcomes"]
    assert_equal "4 h par mois", m["details"]["envelope"]
    assert_equal @admin_user.member.display_name, m["referent"]["name"]
    assert_equal "/my/missions/#{@open.id}", m["v1_href"]
    assert_nil m["assignment"]
    assert m["interest"]["open"]
    assert_nil m["interest"]["mine"]
    assert_equal [ "Je connais la grainothèque" ], m["interest"]["items"].map { _1["note"] }
    assert_nil m["proposal"]
  end

  test "« Ça m'intéresse » avec un mot, le changer, le retirer ; même origine exigée ; fermé sur une mission pourvue" do
    sign_in_as @user
    post "/api/v1/my/missions/#{@open.id}/interest", params: { note: "Libre le samedi" }, as: :json
    assert_response :forbidden

    post "/api/v1/my/missions/#{@open.id}/interest", params: { note: "Libre le samedi" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Libre le samedi", json["member_mission"]["interest"]["mine"]["note"]
    assert json["notice"].present?
    assert_equal "Libre le samedi", @open.interest_of(@member).note

    post "/api/v1/my/missions/#{@open.id}/interest", params: { note: "Et le dimanche" }, headers: ORIGIN, as: :json
    assert_equal 1, @open.interests.where(member: @member).count
    assert_equal "Et le dimanche", @open.reload.interest_of(@member).note

    post "/api/v1/my/missions/#{@open.id}/interest", params: { note: "x" * 501 }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    post "/api/v1/my/missions/#{@open.id}/interest", params: { note: [ "x" ] }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content

    delete "/api/v1/my/missions/#{@open.id}/interest", headers: ORIGIN
    assert_response :success
    assert_nil json["member_mission"]["interest"]["mine"]
    assert_not @open.interests.exists?(member: @member)

    post "/api/v1/my/missions/#{@filled.id}/interest", headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "mission_closed", json.dig("error", "code")
    assert_not @filled.interests.exists?(member: @member)
  end

  test "le « +1 » d'une idée, le retirer ; jamais sur sa propre idée ni une mission décidée" do
    sign_in_as @user
    post "/api/v1/my/missions/#{@idea.id}/vote", headers: ORIGIN
    assert_response :success
    assert json["member_mission"]["proposal"]["vote"]["voted"]
    assert_equal 1, @idea.votes.count

    delete "/api/v1/my/missions/#{@idea.id}/vote", headers: ORIGIN
    assert_response :success
    assert_equal 0, @idea.votes.count

    post "/api/v1/my/missions/#{@open.id}/vote", headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "not_a_proposal", json.dig("error", "code")

    sign_in_as @admin_user
    get "/api/v1/my/missions/#{@idea.id}"
    assert_not json["member_mission"]["proposal"]["vote"]["can_vote"]
    post "/api/v1/my/missions/#{@idea.id}/vote", headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal 0, @idea.votes.count
  end

  test "en prise d'identité : on lit comme le membre, les gestes sont refusés" do
    @admin_user.update!(superadmin: true)
    sign_in_as @admin_user
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert_equal @user, ImpersonationSession.order(:id).last.target_user

    get "/api/v1/my/missions"
    assert_response :success
    assert_nil json["member_missions"]["quest"]
    get "/api/v1/my/missions/#{@open.id}"
    assert_not json["member_mission"]["interest"]["can_act"]

    [ [ :post, "interest" ], [ :delete, "interest" ], [ :post, "vote" ], [ :delete, "vote" ] ].each do |verb, action|
      target = action == "vote" ? @idea : @open
      send(verb, "/api/v1/my/missions/#{target.id}/#{action}", headers: ORIGIN)
      assert_response :forbidden
      assert_equal "impersonation_refused", json.dig("error", "code")
    end
    assert_not @open.interests.exists?(member: @member)
    assert_equal 0, @idea.votes.count
  end

  test "sans fiche : 404 ; sans adhésion : 403 ; sans session : 401 ; un jeton sans projecto : 403" do
    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/missions"
    assert_response :not_found
    assert_equal "no_member", json.dig("error", "code")

    bearer = User.create!(full_name: "Lou Porteur", email_address: "lou@exemple.org", password: "password123lou")
    @hub.memberships.create!(user: bearer, role: "member")
    outside = Member.create!(name: "Lou Porteur", email: "lou.porteur@exemple.org")
    bearer.update_columns(member_id: outside.id)
    assert_not outside.asbl_member?
    sign_in_as bearer
    get "/api/v1/my/missions"
    assert_response :forbidden
    assert_equal "not_a_member", json.dig("error", "code")

    reset!
    get "/api/v1/my/missions"
    assert_response :unauthorized

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/missions", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end
end
