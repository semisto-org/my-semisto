require "test_helper"

# v2 : « Ajouter une activité » (`GET` et `POST /api/v1/my/academy/sessions/new`),
# pour l'écran React `/app/academy/sessions/new`. Le même service que l'écran v1
# `/academio/activities/new` (Academio::NewSession), la même garde (le grant
# `academio` dans le hub courant), rien d'un autre hub.
class ApiMyAcademyNouvelleTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice", email: "iris@exemple.org")
    @type = @hub.training_types.create!(name: "Stage court", description: "Cinq jours au jardin", color: "#EF4444",
                                        default_categories: "Adulte | 350 | 100 | 14", trainer_ids: [ @formatrice.id ])
    @lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    @compatible = @hub.training_locations.create!(name: "Verger d'Erpent", compatible_training_type_ids: [ @type.id ])
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/academy/sessions/new", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_nouvelle")
  end

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  def creer(session)
    post "/api/v1/my/academy/sessions/new", params: { session: session }, headers: ORIGINE, as: :json
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "sans type : les types du hub, sans formulaire" do
    n = lire
    assert_equal [ { "id" => @type.id, "nom" => "Stage court", "couleur" => "#EF4444", "description" => "Cinq jours au jardin", "etapes" => 0 } ], n["types"]
    assert_nil n["formulaire"]
    assert_empty n["lieux"]
    assert_equal %w[open invite closed], n["modes_inscription"].map { |m| m["cle"] }
    assert_equal "Ouverte", n["modes_inscription"].first["libelle"]
    assert_equal "/app/academy/types/new", n.dig("liens", "nouveau_type")
  end

  test "avec un type : le formulaire pré-rempli comme en v1, lieux compatibles d'abord, animateur·rices" do
    n = lire(type: @type.id)
    f = n["formulaire"]
    v1 = Academio::NewSession.for_type(@hub, @type)
    assert_equal [ @type.id, "Stage court", "350", "100", 14, "open" ], f.values_at("type_id", "nom", "prix", "acompte", "places", "inscription")
    assert_equal v1.vat_rate, f["tva"]
    assert_equal [ @formatrice.id ], f["animateur_ids"]
    assert_equal [ { "date" => nil, "debut" => "09:00", "fin" => "17:00" } ], f["journees"]
    assert f["lancer_workflow"]
    assert_equal 0, f["etapes_workflow"]
    assert_equal [ [ "Verger d'Erpent", true ], [ "Les 4 Sources", false ] ], n["lieux"].map { |l| l.values_at("nom", "compatible") }
    assert_includes n["animateurs"], { "id" => @formatrice.id, "nom" => @formatrice.display_name }
  end

  test "crée la session comme la v1 : projet, séances, prix, et l'adresse de sa page v2" do
    assert_difference -> { @hub.projects.where(kind: "academy").count }, 1 do
      creer(training_type_id: @type.id, name: "Stage court, mars", training_location_id: @lieu.id,
            facilitator_ids: [ @formatrice.id ], price_euros: "320", deposit_euros: "80", vat_rate: "21",
            max_participants: 12, registration_mode: "invite", requires_accommodation: true, start_workflow: false,
            days: [ { date: "2027-03-16", starts: "09:30", ends: "16:30" }, { date: "2027-03-15", starts: "09:00", ends: "17:00" } ])
    end
    assert_response :created
    session = @hub.projects.order(:id).last
    body = JSON.parse(response.body)["session"]
    assert_equal session.id, body["id"]
    assert_equal session.training_root.id, body["session_id"]
    assert_equal "/app/academy/sessions/#{session.training_root.id}/overview", body["url"]

    assert_equal [ @type, @lieu, [ @formatrice.id ], 12, "invite", true ],
                 [ session.training_type, session.training_location, session.facilitator_ids, session.max_participants,
                   session.registration_mode, session.requires_accommodation ]
    assert_equal [ Date.new(2027, 3, 15), Date.new(2027, 3, 16) ], [ session.starts_on, session.ends_on ]
    assert session.members.include?(@moi)
    base = session.training_root.recordable.base_category
    assert_equal [ 32_000, 8_000 ], [ base.price_cents, base.deposit_cents ]
    assert_equal 2, Recording.active.where(bucket: session, recordable_type: "ScheduleEntry").count
    assert_nil session.workflow_started_at
  end

  test "lance le workflow du type quand on le demande" do
    WorkflowTemplate.apply_default!(@type)
    assert lire(type: @type.id).dig("formulaire", "etapes_workflow").positive?
    creer(training_type_id: @type.id, name: "Stage court, avril", start_workflow: true, registration_mode: "open",
          days: [ { date: 2.months.from_now.to_date.iso8601, starts: "09:00", ends: "17:00" } ])
    assert_response :created
    assert @hub.projects.order(:id).last.workflow_started_at
  end

  test "par cookie, une écriture d'une autre origine est refusée" do
    assert_no_difference -> { Project.count } do
      post "/api/v1/my/academy/sessions/new", params: { session: { training_type_id: @type.id, name: "Ailleurs", registration_mode: "open" } }, as: :json
    end
    assert_response :forbidden
    assert_equal "cross_origin", JSON.parse(response.body).dig("error", "code")
  end

  test "un nom vide ou une journée à l'envers : 422 avec les messages de la v1, rien de créé" do
    assert_no_difference -> { Project.count } do
      creer(training_type_id: @type.id, name: "", registration_mode: "open", days: [ { date: "2027-03-15", starts: "17:00", ends: "09:00" } ])
    end
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "invalid", error["code"]
    assert(error["messages"].any? { |m| m.start_with?("La journée du ") && m.include?("finit avant de commencer") }, "le message commence par une majuscule")
  end

  test "isolation : type, lieu et animateur·rice d'un autre hub refusés ou ignorés" do
    elsewhere = hubs(:catalunya).training_types.create!(name: "Poda")
    venue_elsewhere = hubs(:catalunya).training_locations.create!(name: "Lleida")
    contact_elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Pau", last_name: "Exemple", email: "pau@exemple.org")

    assert_nil lire(type: elsewhere.id)["formulaire"]
    assert_not_includes response.body, "Poda"

    assert_no_difference -> { Project.count } do
      creer(training_type_id: elsewhere.id, name: "Poda", registration_mode: "open")
    end
    assert_response :unprocessable_content

    creer(training_type_id: @type.id, name: "Ici", registration_mode: "open",
          training_location_id: venue_elsewhere.id, facilitator_ids: [ contact_elsewhere.id, @formatrice.id ])
    assert_response :created
    session = @hub.projects.order(:id).last
    assert_nil session.training_location
    assert_equal [ @formatrice.id ], session.facilitator_ids
  end

  test "sans le grant academio dans ce hub : 403 en lecture et en écriture" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/sessions/new"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_not_includes response.body, "Stage court"
    assert_no_difference -> { Project.count } do
      creer(training_type_id: @type.id, name: "Interdit", registration_mode: "open")
    end
    assert_response :forbidden
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    post "/api/v1/my/academy/sessions/new", params: { session: { training_type_id: @type.id, name: "Jeton", registration_mode: "open" } },
                                        headers: auth_for(@moi, %w[projecto]), as: :json
    assert_response :forbidden
    post "/api/v1/my/academy/sessions/new", params: { session: { training_type_id: @type.id, name: "Jeton", registration_mode: "open" } },
                                        headers: auth_for(@moi, %w[projecto academio]), as: :json
    assert_response :created
  end

  test "l'accueil Activités mène « Ajouter une activité » à la v2" do
    get "/api/v1/my/academy/activities"
    assert_equal "/app/academy/sessions/new", JSON.parse(response.body).dig("academy_activities", "actions", "ajouter_activite")
  end
end
