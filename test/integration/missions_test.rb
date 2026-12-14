require "test_helper"

# 2026-11-03 — les missions des Food Forest Heroes, étape 1 : les admins du
# hub publient et corrigent ; les membres lisent et disent « Ça m'intéresse »
# avec un petit mot publié sur la mission.
class MissionsTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member) # admin de Wallonie
    @admin.update!(name: "Michael Brasseur")
    @member = members(:two_member) # simple membre
    @member.update!(name: "Mohammad Ali")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def mission!(**attrs)
    Mission.create!({ hub: @hub, title: "Tenir la grainothèque", places: 2, category: "nursery_school",
                      duration_kind: "role", hours_envelope: 8, location: "Jardins d'ici" }.merge(attrs))
  end

  def form_params(**overrides)
    { mission: { rows_sent: "1", hub_id: @hub.id.to_s, title: "Coordonner Semisto Experience aux Jardins d'ici", description: "<p>Accueillir les groupes.</p>",
                 category: "experience", status: "open", duration_kind: "one_off", starts_on: "2026-11-08", ends_on: "2027-03-31",
                 places: "3", hours_envelope: "20", location_kind: "on_site", location: "Namur", first_step: "1",
                 referent_id: @admin.id.to_s,
                 outcomes: { "a" => { title: "3 visites guidées par mois", achieved: "0" } },
                 indicators: { "a" => { name: "Visiteurs accueillis", unit: "personnes", target: "200", value: "0" } },
                 photos: { "a" => { image: fixture_file_upload("avatar.png", "image/png"), caption: "Les Jardins d'ici" } } }.merge(overrides) }
  end

  test "l'admin publie une mission complète, et le membre la lit" do
    sign_in_portal(@admin)
    get "/my/missions"
    assert_response :success
    assert_select "[data-testid=mission-new]"
    get "/my/missions/new"
    assert_response :success
    assert_select "[data-testid=mission-form]"
    assert_select "[data-testid=mission-referent-field]"

    assert_difference -> { Mission.count }, 1 do
      post "/my/missions", params: form_params
    end
    mission = Mission.last
    assert_redirected_to "/my/missions/#{mission.id}"
    assert_equal [ @hub, "experience", 3, 20, @admin, @admin, true ],
                 [ mission.hub, mission.category, mission.places, mission.hours_envelope.to_i, mission.referent, mission.created_by, mission.first_step ]
    assert_equal [ "3 visites guidées par mois" ], mission.outcomes.map(&:title)
    assert_equal [ "Les Jardins d'ici" ], mission.photos.map(&:caption)

    sign_in_portal(@member)
    get "/my/missions"
    assert_select "[data-testid=mission-new]", 0
    assert_select "[data-testid=missions-open] [data-testid=mission-card]", 1
    assert_select "[data-testid=mission-first-step]", 1
    get "/my/missions/#{mission.id}"
    assert_response :success
    assert_select "[data-testid=mission-edit]", 0
    assert_select "[data-testid=mission-title]", text: mission.title
    assert_select "[data-testid=mission-description]", text: /Accueillir les groupes/
    assert_select "[data-testid=mission-photo-caption]", text: "Les Jardins d'ici"
    assert_select "[data-testid=mission-outcome]", text: /3 visites guidées/
    assert_select "[data-testid=mission-indicator]", text: /0 sur 200/
    assert_select "[data-testid=mission-duration]", text: /Ponctuelle, du 8 novembre 2026 au 31 mars 2027/
    assert_select "[data-testid=mission-envelope]", text: /20 h au total/
    assert_select "[data-testid=mission-referent]", text: /Michael Brasseur/
  end

  test "un membre ne crée ni ne corrige une mission" do
    mission = mission!
    sign_in_portal(@member)
    get "/my/missions/new"
    assert_response :not_found
    assert_no_difference -> { Mission.count } do
      post "/my/missions", params: form_params
    end
    assert_response :not_found
    patch "/my/missions/#{mission.id}", params: { mission: { title: "Piraté" } }
    assert_response :not_found
    assert_equal "Tenir la grainothèque", mission.reload.title
  end

  test "l'admin corrige : les lignes retirées disparaissent, l'ordre suit le formulaire" do
    mission = mission!
    first = mission.outcomes.create!(title: "Ouvrir chaque mercredi", position: 0)
    second = mission.outcomes.create!(title: "Un inventaire par saison", position: 1)
    sign_in_portal(@admin)
    get "/my/missions/#{mission.id}/edit"
    assert_response :success
    assert_select "[data-mission-rows-target=list] [data-testid=mission-outcome-row]", 2

    patch "/my/missions/#{mission.id}", params: { mission: { rows_sent: "1", title: "Tenir la grainothèque de Namur", status: "filled",
                                                             outcomes: { "x" => { id: second.id, title: "Un inventaire par saison", achieved: "1" } } } }
    assert_redirected_to "/my/missions/#{mission.id}"
    mission.reload
    assert_equal [ "Tenir la grainothèque de Namur", "filled" ], [ mission.title, mission.status ]
    assert_equal [ second.id ], mission.outcomes.pluck(:id)
    assert mission.outcomes.first.achieved?
    assert_not MissionOutcome.exists?(first.id)
  end

  test "une erreur se dit en français et garde le formulaire" do
    sign_in_portal(@admin)
    post "/my/missions", params: form_params(title: "", places: "0")
    assert_response :unprocessable_entity
    assert_select "[data-testid=mission-errors]", text: /Le titre/
  end

  test "« Ça m'intéresse » : le mot est publié, se corrige et se retire" do
    mission = mission!
    sign_in_portal(@member)
    get "/my/missions/#{mission.id}"
    assert_select "[data-testid=mission-interest-form]"

    post "/my/missions/#{mission.id}/interest", params: { note: "Je passe tous les samedis." }
    assert_redirected_to "/my/missions/#{mission.id}"
    follow_redirect!
    assert_select "[data-testid=mission-interest-yours]"
    assert_select "[data-testid=mission-interest-text]", text: "Je passe tous les samedis."

    post "/my/missions/#{mission.id}/interest", params: { note: "Samedi et dimanche." }
    assert_equal 1, mission.interests.count
    assert_equal "Samedi et dimanche.", mission.interests.first.note

    sign_in_portal(@admin)
    get "/my/missions"
    assert_select "[data-testid=mission-card-interested]", text: /1 personne intéressée/

    sign_in_portal(@member)
    delete "/my/missions/#{mission.id}/interest"
    assert_equal 0, mission.interests.count
  end

  test "une mission pourvue ne prend plus de « Ça m'intéresse »" do
    mission = mission!(status: "filled")
    sign_in_portal(@member)
    post "/my/missions/#{mission.id}/interest", params: { note: "Moi !" }
    assert_equal 0, mission.interests.count
    get "/my/missions"
    assert_select "[data-testid=missions-filled] [data-testid=mission-card]", 1
  end

  test "une mission archivée n'est lue que par l'admin, une mission d'un autre hub par personne" do
    archived = mission!(status: "archived")
    elsewhere = Mission.create!(hub: hubs(:catalunya), title: "Missió", places: 1)
    sign_in_portal(@member)
    get "/my/missions/#{archived.id}"
    assert_response :not_found
    get "/my/missions/#{elsewhere.id}"
    assert_response :not_found

    sign_in_portal(@admin)
    get "/my/missions/#{archived.id}"
    assert_response :success
    assert_select "[data-testid=mission-not-public]"
    get "/my/missions"
    assert_select "[data-testid=missions-archived] [data-testid=mission-card]", 1
  end

  test "le filtre par chantier et la recherche" do
    mission!
    mission!(title: "Animer un stand", category: "communication", location: "Liège")
    sign_in_portal(@member)
    get "/my/missions", params: { category: "communication" }
    assert_select "[data-testid=mission-card]", 1
    get "/my/missions", params: { q: "grainotheque" }
    assert_select "[data-testid=mission-card]", 1
    assert_select "[data-testid=mission-card]", text: /Tenir la grainothèque/
  end

  test "en prise d'identité, l'admin ne lève pas la main à la place du membre" do
    mission = mission!
    InterfaceGrant.create!(user: users(:one), interface: "contacto", hub: @hub)
    contact = @hub.contacts.create!(kind: "person", first_name: "Mohammad", last_name: "Ali", email: "two-mission@example.com", member: @member)
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    post impersonate_contacto_contact_path(contact)
    get "/my/auth/verify", params: { token: Rack::Utils.parse_query(URI(response.location).query)["token"] }

    post "/my/missions/#{mission.id}/interest", params: { note: "Moi" }
    assert_equal 0, mission.interests.count
    assert_equal I18n.t("missions.impersonation_refused"), flash[:alert]
  end

  test "l'entrée « Food Forest Heroes » est dans la navigation des membres" do
    sign_in_portal(@member)
    get "/my/missions"
    assert_select "a[href='/missions']", text: /Food Forest Heroes/
  end
  test "le hub produit Terranova n'est pas un hub de missions, et pas de « Voter » sans candidat" do
    product = Hub.product!
    product.memberships.find_or_create_by!(user: @admin.user) { _1.role = "admin" }.update!(role: "admin")
    assert_includes CarnetTeamMember.admin_hub_ids(@admin), product.id
    assert_not_includes Mission.hub_ids_for(@admin), product.id
    assert_includes Mission.hub_ids_for(@admin), @hub.id
    travel_to Date.new(2026, 11, 3) do
      sign_in_portal(@admin)
      get "/my/missions"
      assert_response :success
      assert_no_match(/#{product.name}/, css_select("[data-testid=hero-of-month]").map(&:text).join)
      assert_select "[data-testid=hero-month-vote-link]", { count: 0 }, "personne n'a semé : rien à voter"
    end
  end
end
