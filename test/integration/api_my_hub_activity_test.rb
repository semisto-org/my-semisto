require "test_helper"

# v2, le fil d'activité du hub (GET /api/v1/my/hub/activity), v1 `activity#feed`.
# Ce que ce banc gèle :
# - le fil traverse les projets du hub, rangés par projet dans chaque journée ;
# - les filtres projet, personne et texte, ceux de l'écran v1 ;
# - l'accès : un projet sur invitation dont je ne suis pas ne s'y lit jamais
#   (ni ses lignes, ni son nom dans les choix du filtre) ; un autre hub non plus ;
# - la pagination par curseur, sans doublon ni trou, filtres repassés ;
# - un élément à la corbeille ne remonte pas ;
# - un jeton sans `projecto` : 403 ; sans session : 401.
class ApiMyHubActivityTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def projet(nom, membres: [ @moi ], hub: @hub, createur: @autre, access: "invite_only")
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: createur, access: access)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: createur)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def poster(projet, titre, il_y_a:, acteur: @autre)
    Current.set(user: acteur, hub: projet.hub) do
      racine = Recording.find_by!(bucket: projet, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: projet, creator: acteur, parent: racine, recordable: Message.new, title: titre)
      Event.where(target: r).delete_all
      Event.create!(bucket: projet, target: r, actor: acteur, action: "created").update_columns(created_at: il_y_a.ago)
      r
    end
  end

  def lire(**params)
    get "/api/v1/my/hub/activity", params: params
    assert_response :success
    JSON.parse(response.body)["hub_activity"]
  end

  def titres(corps) = corps["jours"].flat_map { _1["projets"] }.flat_map { _1["lignes"] }.filter_map { _1["titre"] }

  test "le fil traverse les projets, rangés par projet dans la journée, avec le silence" do
    a = projet("Verger des Sources")
    b = projet("Haie vive")
    poster(a, "Plan de plantation", il_y_a: 1.hour)
    poster(b, "Choix des essences", il_y_a: 2.hours)
    poster(a, "Vieux message", il_y_a: 4.days)

    corps = lire
    jours = corps["jours"]
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], jours.map { _1["date"] }
    assert_equal 3, jours.second["silence"]
    assert_equal [ "Haie vive", "Verger des Sources" ], jours.first["projets"].map { _1["name"] }.sort
    ligne = jours.first["projets"].find { _1["id"] == a.id }["lignes"].sole
    assert_equal "Plan de plantation", ligne["titre"]
    assert_equal({ "app" => "/projects/#{a.id}/messages/#{ligne["recording_id"]}" }, ligne["lien"])
    assert_nil corps["suite"]
    assert_equal({ "project_id" => nil, "person_id" => nil, "q" => "" }, corps["filtres"])
  end

  test "les choix des filtres : les projets que je peux lire, les membres du hub" do
    ouvert = projet("Ouvert", membres: [], access: "all_access")
    mien = projet("Mien")
    ferme = projet("Standard fermé", membres: [])
    corps = lire
    assert_includes corps["projets"].map { _1["id"] }, ouvert.id
    assert_includes corps["projets"].map { _1["id"] }, mien.id
    assert_not_includes corps["projets"].map { _1["id"] }, ferme.id
    assert_not_includes response.body, "Standard fermé"
    assert_includes corps["personnes"].map { _1["id"] }, @autre.id
  end

  test "filtre par projet, par personne et par texte" do
    a = projet("Verger des Sources")
    b = projet("Haie vive")
    poster(a, "Plan de plantation", il_y_a: 1.hour, acteur: @autre)
    poster(b, "Choix des essences", il_y_a: 2.hours, acteur: @moi)

    assert_equal [ "Plan de plantation" ], titres(lire(project_id: a.id))
    assert_equal [ a.id ], lire(project_id: a.id)["filtres"].values_at("project_id")
    assert_equal [ "Choix des essences" ], titres(lire(person_id: @moi.id))
    assert_equal [ "Choix des essences" ], titres(lire(q: "essences"))
    assert_equal [ "Plan de plantation" ], titres(lire(q: "verger")), "le nom du projet se cherche aussi"
    assert_equal [ "Choix des essences" ], titres(lire(project_id: b.id, person_id: @moi.id))
    assert_empty titres(lire(project_id: a.id, person_id: @moi.id))
  end

  test "une personne d'un autre hub est ignorée, pas honorée" do
    a = projet("Verger")
    poster(a, "Ici", il_y_a: 1.hour)
    etranger = User.create!(full_name: "Camille Etrangere", email_address: "camille.etrangere@exemple.org", password: "secret-123456")
    corps = lire(person_id: etranger.id)
    assert_nil corps["filtres"]["person_id"]
    assert_equal [ "Ici" ], titres(corps)
  end

  test "un projet sur invitation dont je ne suis pas ne se lit jamais, même filtré dessus" do
    ferme = projet("Standard fermé", membres: [])
    poster(ferme, "Secret de famille", il_y_a: 1.hour)
    poster(projet("Ouvert", access: "all_access"), "Public", il_y_a: 2.hours)
    assert_equal [ "Public" ], titres(lire)
    assert_empty titres(lire(project_id: ferme.id))
    assert_not_includes response.body, "Secret de famille"
    assert_empty titres(lire(q: "Secret"))
  end

  test "un projet d'un autre hub ne s'y lit pas" do
    ailleurs = hubs(:catalunya)
    p = projet("Huerta", hub: ailleurs)
    poster(p, "Autre hub", il_y_a: 1.hour)
    assert_not_includes titres(lire), "Autre hub"
    assert_not_includes titres(lire(project_id: p.id)), "Autre hub"
  end

  test "un élément à la corbeille ne remonte pas" do
    p = projet("Verger")
    poster(p, "Visible", il_y_a: 1.hour)
    poster(p, "Jeté", il_y_a: 2.hours).update_columns(status: "trashed")
    assert_equal [ "Visible" ], titres(lire)
    assert_not_includes response.body, "Jeté"
  end

  test "la tranche suivante reprend au curseur, sans doublon ni trou, filtres repassés" do
    p = projet("Verger")
    limite = ActivityController::PAGE_LIMIT
    tous = (1..limite + 4).map { |i| poster(p, "Message #{i}", il_y_a: (i * 5).minutes) }

    premiere = lire(project_id: p.id)
    suite = premiere["suite"]
    assert suite
    assert_equal %w[after_day cursor_at cursor_id], suite.keys.sort
    seconde = lire(project_id: p.id, **suite.symbolize_keys)
    assert_nil seconde["suite"]
    ids = ->(corps) { corps["jours"].flat_map { _1["projets"] }.flat_map { _1["lignes"] }.filter_map { _1["recording_id"] } }
    a, b = ids.(premiere), ids.(seconde)
    assert_equal limite, a.size
    assert_empty a & b
    assert_equal tous.map(&:id).sort, (a + b).sort
  end

  test "un curseur illisible est ignoré, pas une erreur 500" do
    poster(projet("Verger"), "Visible", il_y_a: 1.hour)
    get "/api/v1/my/hub/activity", params: { cursor_at: [ "x" ], cursor_id: [ "y" ], after_day: [ "z" ] }
    assert_response :success
  end

  test "un filtre non scalaire (project_id[]=1) est ignoré, pas une erreur 500" do
    a = projet("Verger")
    poster(a, "Ici", il_y_a: 1.hour)
    get "/api/v1/my/hub/activity", params: { project_id: [ a.id ], person_id: { "x" => "1" } }
    assert_response :success
    corps = JSON.parse(response.body)["hub_activity"]
    assert_nil corps["filtres"]["project_id"]
    assert_nil corps["filtres"]["person_id"]
    assert_equal [ "Ici" ], titres(corps)
  end

  test "chaque projet du jour dit s'il est étoilé par moi" do
    a = projet("Verger des Sources")
    b = projet("Haie vive")
    poster(a, "Plan", il_y_a: 1.hour)
    poster(b, "Choix", il_y_a: 2.hours)
    a.project_memberships.find_by!(user: @moi).update!(starred: true)
    groupes = lire["jours"].first["projets"]
    assert_equal true, groupes.find { _1["id"] == a.id }["starred"]
    assert_equal false, groupes.find { _1["id"] == b.id }["starred"]
  end

  test "un jeton sans projecto : 403" do
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/hub/activity", headers: { "Authorization" => "Bearer #{jeton}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    reset!
    get "/api/v1/my/hub/activity"
    assert_response :unauthorized
  end
end
