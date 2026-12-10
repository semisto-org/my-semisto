require "test_helper"

# Michael, 2026-09-30 — « on a un projet par pôle : Academy, Design Labs,
# Pépinière-école, Food Forest Heroes. Ces projets doivent être affichés
# au-dessus des dossiers sur la page d'accueil (ceux auxquels l'utilisateur a
# accès). Donc tout en haut le beau bloc pour le HQ, puis les 4 projets de
# pôles, puis les dossiers. »
class HomeFeaturedProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @hub.ensure_hq!(@admin)
    @academy = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @admin,
                               access: "all_access", featured: true)
    @ordinaire = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin, access: "all_access")
    @hub.folders.create!(name: "Chantiers")
  end

  test "l'accueil rend les projets mis en avant entre le QG et les dossiers" do
    get root_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=home-featured] [data-testid=featured-project-#{@academy.id}]", 1
    assert_select "[data-testid=home-featured] [data-testid=featured-project-#{@ordinaire.id}]", 0
    corps = response.body
    qg = corps.index('data-testid="home-hq-band"')
    rangee = corps.index('data-testid="home-featured"')
    dossiers = corps.index('data-testid="home-folders"')
    assert qg && rangee && dossiers
    assert_operator qg, :<, rangee, "les projets mis en avant viennent APRÈS le QG"
    assert_operator rangee, :<, dossiers, "… et AVANT les dossiers"
  end

  # Michael, 2026-09-30 (décision B) : « À lire » reste juste sous le QG, AVANT
  # les projets de pôle.
  test "« À lire » passe entre le QG et les projets mis en avant" do
    conv = PingConversation.create!(hub: @hub, name: "Coordination")
    [ @admin, @membre ].each { |u| conv.ping_participants.create!(user: u) }
    conv.ping_messages.create!(creator: @membre, body: "Tu as vu ?")

    get root_path(ancienne: 1)
    corps = response.body
    qg = corps.index('data-testid="home-hq-band"')
    a_lire = corps.index('data-testid="home-a-lire"')
    rangee = corps.index('data-testid="home-featured"')
    assert qg && a_lire && rangee, "les trois blocs doivent être rendus"
    assert_operator qg, :<, a_lire
    assert_operator a_lire, :<, rangee, "« À lire » vient AVANT les projets de pôle"
  end

  test "un projet mis en avant ne revient pas dans les favoris ni les récents" do
    @academy.project_memberships.create!(user: @admin, starred: true)
    get root_path(ancienne: 1)
    assert_select "[data-testid=project-card-#{@academy.id}]", 0
    assert_select "[data-testid=project-card-#{@ordinaire.id}]", 1
  end

  test "seuls ceux auxquels la personne a accès sont rendus" do
    cache = Project.create!(hub: @hub, name: "Design Lab", kind: "circle", creator: @admin,
                            access: "invite_only", featured: true)
    cache.project_memberships.create!(user: @admin)
    sign_in_as @membre
    post switch_hub_path(@hub)

    get root_path(ancienne: 1)
    assert_select "[data-testid=featured-project-#{@academy.id}]", 1
    assert_select "[data-testid=featured-project-#{cache.id}]", 0
  end

  test "aucune rangée quand rien n'est mis en avant" do
    @academy.update!(featured: false)
    get root_path(ancienne: 1)
    assert_select "[data-testid=home-featured]", 0
  end

  test "un admin met en avant depuis le ··· du projet, et retire" do
    get project_path(@ordinaire, ancienne: 1)
    assert_select "[data-testid=toggle-featured]", 1

    patch project_path(@ordinaire), params: { project: { featured: true } }
    assert @ordinaire.reload.featured?
    patch project_path(@ordinaire), params: { project: { featured: false } }
    assert_not @ordinaire.reload.featured?
  end

  test "un simple membre n'a ni la bascule ni la porte" do
    @ordinaire.project_memberships.create!(user: @membre)
    sign_in_as @membre
    post switch_hub_path(@hub)

    get project_path(@ordinaire, ancienne: 1)
    assert_select "[data-testid=toggle-featured]", 0
    patch project_path(@ordinaire), params: { project: { featured: true } }
    assert_not @ordinaire.reload.featured?
  end

  test "l'API lit le drapeau, et le refuse en le nommant à un non-admin" do
    jeton_admin = ApiToken.create!(user: @admin, hub: @hub, name: "a", scopes: %w[projecto])
    get "/api/v1/projects/#{@academy.id}", headers: { "Authorization" => "Bearer #{jeton_admin.raw_token}" }
    assert_equal true, JSON.parse(response.body).dig("project", "featured")

    patch "/api/v1/projects/#{@ordinaire.id}", params: { featured: true },
          headers: { "Authorization" => "Bearer #{jeton_admin.raw_token}" }
    assert_response :success
    assert @ordinaire.reload.featured?

    @academy.project_memberships.create!(user: @membre)
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "m", scopes: %w[projecto])
    patch "/api/v1/projects/#{@academy.id}", params: { featured: false },
          headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "featured_admin_only", JSON.parse(response.body).dig("error", "code")
    assert @academy.reload.featured?
  end

  # Rattacher Food Forest Heroes à « In Situ » (Michael, 2026-09-30) : l'API
  # doit dire quel id est quel pôle, puis l'écrire — jamais un pôle d'un autre hub.
  test "l'API liste les pôles du hub et rattache un projet à l'un d'eux" do
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: "a", scopes: %w[projecto]).raw_token}" }
    in_situ = @hub.poles.find_or_create_by!(canonical_key: "in_situ") { |p| p.label = "In Situ" }
    ailleurs = hubs(:catalunya).poles.find_or_create_by!(canonical_key: "in_situ") { |p| p.label = "In Situ" }

    get "/api/v1/poles", headers: auth
    assert_response :success
    poles = JSON.parse(response.body)["poles"]
    assert_includes poles.map { |p| p["id"] }, in_situ.id
    assert_not_includes poles.map { |p| p["id"] }, ailleurs.id, "aucun pôle d'un autre hub"
    assert_equal "In Situ", poles.find { |p| p["id"] == in_situ.id }["label"]

    patch "/api/v1/projects/#{@academy.id}", params: { pole_id: in_situ.id }, headers: auth
    assert_response :success
    assert_equal in_situ.id, @academy.reload.pole_id

    patch "/api/v1/projects/#{@academy.id}", params: { pole_id: ailleurs.id }, headers: auth
    assert_response :unprocessable_content
    assert_equal in_situ.id, @academy.reload.pole_id
  end
end
