require "test_helper"

# #344 — les projets par l'API. Le projet est le bucket : sans lui, `POST /recordings`
# n'a pas de `project_id` à viser.
class ApiProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)        # admin du hub wallonie (fixture)
    @member = users(:two)      # simple membre du hub wallonie
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Campagne presse", kind: "circle", creator: @user)
  end

  # ── Auth & scope ───────────────────────────────────────────────────────────

  test "requires a valid token" do
    get "/api/v1/projects"
    assert_response :unauthorized
  end

  test "refuses a token without the projecto scope" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    get "/api/v1/projects", headers: { "Authorization" => "Bearer #{planto.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  # ── Index ──────────────────────────────────────────────────────────────────

  test "lists the projects of the current hub" do
    get "/api/v1/projects", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["projects"]
    assert_includes body.map { |p| p["id"] }, @project.id
    assert_equal "active", body.find { |p| p["id"] == @project.id }["status"]
  end

  test "filters by name with q" do
    Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user)

    get "/api/v1/projects", params: { q: "presse" }, headers: @auth
    assert_response :success
    assert_equal [ @project.id ], JSON.parse(response.body)["projects"].map { |p| p["id"] }
  end

  test "hub isolation: a project of another hub is invisible and 404 on show" do
    foreign = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)

    get "/api/v1/projects", headers: @auth
    assert_not_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, foreign.id

    get "/api/v1/projects/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  # La même règle que l'accueil web : l'API ne donne pas plus que l'UI au même user.
  # #1170 — L'INDEX NE BOUGE PAS, LE DÉTAIL S'OUVRE. « Il n'y aurait pas de projet
  # secret dans Terranova » : `GET /projects/{id}` répond 200 avec `writable:
  # false`. La liste, elle, reste bornée à la spine sauf `?scope=hub` explicite.
  test "an invite_only project stays out of the list, but its detail reads" do
    private_project = Project.create!(hub: @hub, name: "Privé", kind: "circle",
                                      creator: @user, access: "invite_only")
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "m", scopes: %w[projecto])
    member_auth = { "Authorization" => "Bearer #{member_token.raw_token}" }

    get "/api/v1/projects", headers: member_auth
    assert_not_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, private_project.id

    get "/api/v1/projects/#{private_project.id}", headers: member_auth
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("project", "writable")

    # Son membre, lui, l'ÉCRIT.

    private_project.project_memberships.create!(user: @member)
    get "/api/v1/projects/#{private_project.id}", headers: member_auth
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("project", "writable")
  end

  # ── Show ───────────────────────────────────────────────────────────────────

  test "shows a project with its installed tools" do
    @project.install_tool!(kind: "todoset", creator: @user)
    get "/api/v1/projects/#{@project.id}", headers: @auth
    assert_response :success
    tools = JSON.parse(response.body)["project"]["tools"]
    todoset = tools.find { |t| t["kind"] == "todoset" }
    assert todoset
    assert todoset["root_recording_id"].present?
  end

  # ── Create ─────────────────────────────────────────────────────────────────

  test "creates a project equipped with the default toolkit, like the UI" do
    assert_difference -> { @hub.projects.count }, 1 do
      post "/api/v1/projects", params: { name: "Nouveau projet", description: "Un test" }, headers: @auth
    end
    assert_response :created
    body = JSON.parse(response.body)["project"]
    project = Project.find(body["id"])

    assert_equal "Nouveau projet", project.name
    assert_equal "Un test", project.description.to_plain_text
    assert_equal "circle", project.kind
    assert_equal @user, project.creator
    assert_includes project.members, @user

    # L'outillage par défaut = celui que le picker de l'UI coche (tous ses outils).
    assert_equal Project::DEFAULT_TOOLS.sort, project.tools.map(&:kind).sort
    assert_equal Project::DEFAULT_TOOLS.sort, body["tools"].map { |t| t["kind"] }.sort

    # Et il est immédiatement utilisable : le Todoset porte son recording racine.
    todoset = body["tools"].find { |t| t["kind"] == "todoset" }
    assert todoset["root_recording_id"].present?
  end

  test "a client can restrict the toolkit with tools[]" do
    post "/api/v1/projects", params: { name: "Minimal", tools: %w[todoset vault] }, headers: @auth
    assert_response :created
    project = Project.find(JSON.parse(response.body)["project"]["id"])
    assert_equal %w[todoset vault].sort, project.tools.map(&:kind).sort
  end

  # ── Les axes d'un design se posent à la création ───────────────────────────
  #
  # Reprendre des designs venus d'un autre outil, c'est en créer plusieurs d'un
  # coup : sans ces trois champs ils naissaient tous en Réception et sans axes,
  # à recorriger un par un à l'écran.

  test "creates a design with its phase and its two axes" do
    post "/api/v1/projects",
         params: { name: "Flaya", kind: "design", design_phase: "detailed_design",
                   design_project_type: "prive", design_kind: "client" },
         headers: @auth
    assert_response :created

    project = Project.find(JSON.parse(response.body)["project"]["id"])
    assert_equal "design", project.kind
    assert_equal "detailed_design", project.design_phase
    assert_equal "prive", project.design_project_type
    assert_equal "client", project.design_kind
  end

  test "the design axes are readable, not just writable" do
    post "/api/v1/projects",
         params: { name: "Relisible", kind: "design", design_phase: "implementation",
                   design_project_type: "collectif", design_kind: "client" },
         headers: @auth
    id = JSON.parse(response.body)["project"]["id"]

    get "/api/v1/projects/#{id}", headers: @auth
    design = JSON.parse(response.body)["project"]["design"]
    assert_equal "implementation", design["phase"]
    assert_equal "collectif", design["project_type"]
    assert_equal "client", design["kind"]
  end

  test "a non-design project carries no design block" do
    get "/api/v1/projects/#{@project.id}", headers: @auth
    assert_nil JSON.parse(response.body)["project"]["design"]
  end

  test "a design created without a phase still starts at reception" do
    post "/api/v1/projects", params: { name: "Sans phase", kind: "design" }, headers: @auth
    assert_response :created
    assert_equal "reception", Project.find(JSON.parse(response.body)["project"]["id"]).design_phase
  end

  test "an invented phase is refused rather than stored and displayed as real" do
    assert_no_difference -> { Project.count } do
      post "/api/v1/projects",
           params: { name: "Phase inventée", kind: "design", design_phase: "co-gestion" },
           headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "an invented project type is refused too" do
    post "/api/v1/projects",
         params: { name: "Type inventé", kind: "design", design_project_type: "particulier" },
         headers: @auth
    assert_response :unprocessable_content
  end

  test "creating without a name returns 422" do
    post "/api/v1/projects", params: { description: "sans nom" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "the created project can immediately host a recording" do
    post "/api/v1/projects", params: { name: "Hébergeur" }, headers: @auth
    project_id = JSON.parse(response.body)["project"]["id"]

    post "/api/v1/recordings",
         params: { type: "Todoset", project_id: project_id, title: "Autre liste" }, headers: @auth
    assert_response :created
  end

  # ── Mise à jour & archivage (vague Notion 11.3, ISC-580) ───────────────────

  test "archives a project without erasing it" do
    patch "/api/v1/projects/#{@project.id}", params: { status: "archived" }, headers: @auth
    assert_response :success
    assert_equal "archived", @project.reload.status
  end

  test "restores an archived project" do
    @project.archive!
    patch "/api/v1/projects/#{@project.id}", params: { status: "active" }, headers: @auth
    assert_response :success
    assert_equal "active", @project.reload.status
  end

  test "refuses to trash a project through the API" do
    patch "/api/v1/projects/#{@project.id}", params: { status: "trashed" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "status_not_settable", JSON.parse(response.body).dig("error", "code")
    assert_equal "active", @project.reload.status
  end

  test "corrects the design axes of a project" do
    design = Project.create!(hub: @hub, name: "Jardin repris", kind: "design", creator: @user)
    patch "/api/v1/projects/#{design.id}",
          params: { design_project_type: "prive", design_kind: "client" }, headers: @auth
    assert_response :success
    assert_equal "prive", design.reload.design_project_type
    assert_equal "client", design.design_kind
  end

  # #1159 — la phase se FRANCHIT (POST /projects/{id}/phase_transitions), elle ne
  # se pose plus en attribut brut : la poser ici sautait la transition composée,
  # l'événement d'activité et le gabarit de to-dos de la phase.
  test "refuses to set the design phase as a raw attribute" do
    design = Project.create!(hub: @hub, name: "Jardin repris", kind: "design", creator: @user)
    patch "/api/v1/projects/#{design.id}", params: { design_phase: "implementation" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "use_phase_transitions", JSON.parse(response.body).dig("error", "code")
    assert_equal "reception", design.reload.design_phase
  end

  test "refuses to change the kind of an existing project" do
    patch "/api/v1/projects/#{@project.id}", params: { kind: "design" }, headers: @auth
    assert_response :success
    assert_equal "circle", @project.reload.kind
  end

  test "does not update a project of another hub" do
    other = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    patch "/api/v1/projects/#{other.id}", params: { status: "archived" }, headers: @auth
    assert_response :not_found
    assert_equal "active", other.reload.status
  end

  # ── #1138 — le suivi du temps se lit, et ne s'écrit que par un admin ───────
  #
  # Sans ce booléen, une cliente de l'API voit ses pointages refusés sans jamais
  # pouvoir dire pourquoi. Il se lit pour TOUT projet, tout kind.

  # #1284 — le côté `false` de ce banc a changé de porteur. Un chantier naît
  # désormais pointable comme le QG ; c'est le projet ORDINAIRE qui garde le
  # défaut de la colonne, et c'est lui qui prouve ici que le drapeau se lit dans
  # les deux valeurs. Ce que le banc mesure — « il se lit pour tout kind » — n'a
  # pas bougé d'un iota.
  test "index and show carry time_tracking_enabled for every kind" do
    qg = @hub.ensure_hq!(@user)
    chantier = Project.create!(hub: @hub, name: "Jardin", kind: "design", creator: @user)
    cercle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @user)
    academy = Project.create!(hub: @hub, name: "Cursus", kind: "academy", creator: @user,
                              time_tracking_enabled: true)

    get "/api/v1/projects", headers: @auth
    assert_response :success
    par_id = JSON.parse(response.body)["projects"].index_by { |p| p["id"] }

    assert_equal true, par_id[qg.id]["time_tracking_enabled"], "le QG naît pointable (#1138)"
    assert_equal true, par_id[chantier.id]["time_tracking_enabled"], "un chantier naît pointable (#1284)"
    assert_equal false, par_id[cercle.id]["time_tracking_enabled"]
    assert_equal true, par_id[academy.id]["time_tracking_enabled"]

    get "/api/v1/projects/#{cercle.id}", headers: @auth
    assert_equal false, JSON.parse(response.body)["project"]["time_tracking_enabled"]
  end

  test "a hub admin creates a project with time tracking already on" do
    post "/api/v1/projects", params: { name: "Chantier", time_tracking_enabled: true }, headers: @auth
    assert_response :created

    body = JSON.parse(response.body)["project"]
    assert_equal true, body["time_tracking_enabled"]
    assert Project.find(body["id"]).time_tracking_enabled?
  end

  test "a hub admin flips the flag through update" do
    patch "/api/v1/projects/#{@project.id}", params: { time_tracking_enabled: true }, headers: @auth
    assert_response :success
    assert @project.reload.time_tracking_enabled?

    patch "/api/v1/projects/#{@project.id}", params: { time_tracking_enabled: false }, headers: @auth
    assert_response :success
    assert_not @project.reload.time_tracking_enabled?
  end

  # Le web RETIRE le champ du `permit` pour un non-admin : il n'a pas de formulaire à
  # expliquer. L'API, elle, ne peut pas avaler un champ en silence — la cliente
  # croirait le projet devenu pointable.
  # C0 (#122) : renommer est un réglage, réservé à l'« Admin du projet » ; ce
  # banc garde la règle du suivi du temps (admin du HUB) pour un admin du projet.
  test "a non-admin token that sends time_tracking_enabled gets 403 and writes nothing" do
    @project.project_memberships.create!(user: @member, role: "admin")
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "m", scopes: %w[projecto])
    member_auth = { "Authorization" => "Bearer #{member_token.raw_token}" }

    patch "/api/v1/projects/#{@project.id}",
          params: { name: "Renommé au passage", time_tracking_enabled: true }, headers: member_auth
    assert_response :forbidden
    assert_equal "time_tracking_admin_only", JSON.parse(response.body).dig("error", "code")
    assert_not @project.reload.time_tracking_enabled?
    assert_equal "Campagne presse", @project.name, "rien n'est écrit — pas même le reste du PATCH"
  end

  # À la création, en revanche, tout membre coche les timesheets, comme sur le
  # formulaire v1 (`projects/new`, Michael 2026-10-28).
  test "a non-admin token may turn time tracking on when creating a project" do
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "m", scopes: %w[projecto])
    member_auth = { "Authorization" => "Bearer #{member_token.raw_token}" }

    assert_difference -> { @hub.projects.count }, 1 do
      post "/api/v1/projects", params: { name: "Pointable", kind: "design", time_tracking_enabled: true }, headers: member_auth
    end
    assert_response :created
    assert @hub.projects.find_by!(name: "Pointable").time_tracking_enabled?
  end

  test "a non-admin token that stays away from the field works as before" do
    membership = @project.project_memberships.create!(user: @member)
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "m", scopes: %w[projecto])
    member_auth = { "Authorization" => "Bearer #{member_token.raw_token}" }

    # C0 (#122) : un « Membre » du projet ne touche pas aux réglages.
    patch "/api/v1/projects/#{@project.id}", params: { name: "Campagne radio" }, headers: member_auth
    assert_response :forbidden
    assert_equal "project_admins_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "Campagne presse", @project.reload.name

    membership.update!(role: "admin")

    patch "/api/v1/projects/#{@project.id}", params: { name: "Campagne radio" }, headers: member_auth
    assert_response :success
    assert_equal "Campagne radio", @project.reload.name
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the project endpoints are published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/projects")
    assert spec["paths"]["/projects"].key?("post")
    assert spec["paths"].key?("/projects/{id}")
    assert spec.dig("components", "schemas", "Project")
  end

  test "the Project schema documents time_tracking_enabled" do
    propriete = OpenapiGenerator.call.dig("components", "schemas", "Project", "properties", "time_tracking_enabled")
    assert propriete, "le schéma Project doit documenter le drapeau (#1138)"
    assert_equal "boolean", propriete["type"]
    assert_match(/admin/, propriete["description"], "la description dit qui peut le changer")
  end

  test "the served openapi.json carries the field too" do
    get "/api/v1/openapi.json", headers: @auth
    assert_response :success
    assert JSON.parse(response.body).dig("components", "schemas", "Project", "properties", "time_tracking_enabled")
  end
end
