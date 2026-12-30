require "test_helper"

# v2 : l'ÉDITEUR du workflow d'un type d'activité (`/app/academy/types/:id/workflow`).
# Ce que l'écran React lit (`GET /my/academy/types/:id/workflow`, avec tous les
# champs d'une étape et les listes de choix) et les deux gestes ajoutés à l'API
# pour suivre l'écran v1 : monter ou descendre une étape
# (`PATCH /academio/types/:id/workflow/steps/:id/move`, jumeau de
# `WorkflowStepsController#move`) et les rôles par défaut
# (`PATCH /academio/types/:id/workflow/roles`, jumeau de `WorkflowsController#roles`).
# Même garde que l'écran : le grant `academio` dans le hub courant.
class ApiAcademyWorkflowEditorTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    @a, @b, @c = %w[Annoncer Confirmer Relancer].each_with_index.map do |title, i|
      @type.workflow_steps.create!(title: title, phase: "before", anchor: "first_day", offset_days: -7 + i, at_time: "09:00", position: i)
    end
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def ordre = @type.workflow_steps.where(phase: "before").order(:position, :id).pluck(:title)

  def bouger(step, direction)
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}/move", headers: ORIGINE, as: :json, params: { direction: direction }
  end

  test "la lecture porte tout ce que le formulaire d'une étape règle, et les listes de choix" do
    action = @a.actions.create!(kind: "email", title: "Infos", subject: "On se voit {prenom}", body: "<p>Bonjour {prenon}</p>",
                                recipients: %w[participants trainers], send_mode: "review", catch_up: true)
    @type.update!(workflow_roles: { "coordination" => users(:two).id })
    other = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    other.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")
    @hub.training_types.create!(name: "Vide", color: "#3B82F6")

    get "/api/v1/my/academy/types/#{@type.id}/workflow"
    assert_response :success
    w = JSON.parse(response.body)["academy_workflow"]
    step = w["phases"].find { |p| p["cle"] == "before" }["etapes"].first
    assert_equal({ "phase" => "before", "ancre" => "first_day", "decalage" => -7, "heure" => "09:00" }, step.slice("phase", "ancre", "decalage", "heure"))
    a = step["actions"].sole
    assert_equal action.id, a["id"]
    assert_equal %w[participants trainers], a["destinataires"]
    assert_equal "On se voit {prenom}", a["objet"]
    assert_includes a["message"], "Bonjour {prenon}"
    assert_not_includes a["message"], "trix-content", "le HTML de l'éditeur, sans l'enveloppe du rendu"
    assert_equal "review", a["envoi"]
    assert a["rattrapage"]
    assert_equal [ "prenon" ], a["variables_inconnues"]

    assert_equal [ { "id" => other.id, "nom" => "Greffe" } ], w["copier_depuis"], "seulement les types qui ont un workflow, pas lui-même"
    coordination = w["roles"].find { |r| r["cle"] == "coordination" }
    assert_equal users(:two).id, coordination["choisi"]
    assert_equal "Qui a créé la session", coordination["vide"]
    assert_equal "Comme la coordination", w["roles"].find { |r| r["cle"] == "trainers" }["vide"]
    assert_includes w["personnes"].map { |p| p["id"] }, @moi.id
    assert_equal WorkflowStep::ANCHORS, w.dig("options", "ancres").map { |x| x["cle"] }
    assert_equal WorkflowAction::VARIABLES, w.dig("options", "variables")
    assert_equal "each_block", w.dig("options", "ancres_par_phase", "before")
  end

  test "monter et descendre une étape dans sa phase ; en bout de phase rien ne bouge" do
    bouger(@c, "up")
    assert_response :success
    assert_equal %w[Annoncer Relancer Confirmer], ordre
    before = JSON.parse(response.body).dig("workflow", "steps").select { |s| s["phase"] == "before" }.map { |s| s["title"] }
    assert_equal %w[Annoncer Relancer Confirmer], before, "la réponse rend le workflow dans son nouvel ordre"

    bouger(@a, "down")
    assert_response :success, response.body
    assert_equal %w[Relancer Annoncer Confirmer], ordre
    bouger(@b, "down")
    assert_response :success
    assert_equal %w[Relancer Annoncer Confirmer], ordre, "Confirmer est déjà en bas de sa phase"
    bouger(@c, "up")
    assert_equal %w[Relancer Annoncer Confirmer], ordre, "Relancer est déjà en haut"

    bouger(@a, "ailleurs")
    assert_response :unprocessable_content
    assert_equal "invalid_direction", JSON.parse(response.body).dig("error", "code")
  end

  test "créer une étape avec insert_after_id : elle se glisse juste après, la phase est renumérotée" do
    post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: ORIGINE, as: :json,
         params: { title: "Entre", phase: "before", anchor: "first_day", offset_days: -5, at_time: "09:00", insert_after_id: @a.id }
    assert_response :created, response.body
    assert_equal %w[Annoncer Entre Confirmer Relancer], ordre
    assert_equal [ 0, 1, 2, 3 ], @type.workflow_steps.where(phase: "before").order(:position, :id).pluck(:position)

    post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: ORIGINE, as: :json,
         params: { title: "Fin", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00", insert_after_id: @c.id }
    assert_response :created
    assert_equal %w[Annoncer Entre Confirmer Relancer Fin], ordre

    post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: ORIGINE, as: :json,
         params: { title: "Sans repère", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00" }
    assert_response :created
    assert_equal "Sans repère", ordre.last, "sans insert_after_id : en fin de phase"
  end

  test "insert_after_id d'un autre type ou d'un autre hub : 422, rien n'est créé" do
    other_type = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    elsewhere = other_type.workflow_steps.create!(title: "Ailleurs", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00", position: 0)
    hub_foreign = hubs(:catalunya)
    foreign = hub_foreign.training_types.create!(name: "Poda", color: "#EF4444")
    the_foreign = foreign.workflow_steps.create!(title: "Étrangère", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00", position: 0)

    [ elsewhere, the_foreign ].each do |intruder|
      assert_no_difference -> { WorkflowStep.unscoped.count } do
        post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: ORIGINE, as: :json,
             params: { title: "Intruse", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00", insert_after_id: intruder.id }
      end
      assert_response :unprocessable_content
      assert_equal "invalid_insert_after", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal %w[Annoncer Confirmer Relancer], ordre
  end

  test "les rôles par défaut : rôles connus, membres du hub seulement ; vide revient à la règle" do
    foreign = User.create!(email_address: "etranger@exemple.org", password: "password-tres-long")
    patch "/api/v1/academio/types/#{@type.id}/workflow/roles", headers: ORIGINE, as: :json,
          params: { roles: { coordination: users(:two).id, trainers: foreign.id, communication: "", inconnu: @moi.id } }
    assert_response :success
    assert_equal({ "coordination" => users(:two).id }, @type.reload.workflow_roles)
    assert_equal({ "coordination" => users(:two).id }, JSON.parse(response.body)["roles"])

    patch "/api/v1/academio/types/#{@type.id}/workflow/roles", headers: ORIGINE, as: :json, params: { roles: { coordination: "" } }
    assert_response :success
    assert_equal({}, @type.reload.workflow_roles)
  end

  test "un email déjà en place s'éteint par le type, sans toucher aux autres réglages" do
    @type.update!(email_settings: { "feedback" => false })
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { email_settings: { balance: false } }
    assert_response :success
    assert_not @type.reload.email_enabled?("balance")
    assert_not @type.email_enabled?("feedback")
    assert @type.email_enabled?("confirmation")
  end

  test "sans le grant academio : 403, rien ne bouge" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    bouger(@c, "up")
    assert_response :forbidden
    patch "/api/v1/academio/types/#{@type.id}/workflow/roles", headers: ORIGINE, as: :json, params: { roles: { coordination: @moi.id } }
    assert_response :forbidden
    assert_equal %w[Annoncer Confirmer Relancer], ordre
    assert_equal({}, @type.reload.workflow_roles)
  end

  test "isolation : le type ou l'étape d'un autre hub n'existe pas (404)" do
    Membership.find_or_create_by!(user: @moi, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    elsewhere = hubs(:catalunya).training_types.create!(name: "Poda", color: "#3B82F6")
    step = elsewhere.workflow_steps.create!(title: "Publicar", phase: "before", anchor: "first_day", offset_days: 0, at_time: "09:00")

    patch "/api/v1/academio/types/#{elsewhere.id}/workflow/steps/#{step.id}/move", headers: ORIGINE, as: :json, params: { direction: "up" }
    assert_response :not_found
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}/move", headers: ORIGINE, as: :json, params: { direction: "up" }
    assert_response :not_found, "l'étape d'un autre type n'est pas une étape de celui-ci"
    patch "/api/v1/academio/types/#{elsewhere.id}/workflow/roles", headers: ORIGINE, as: :json, params: { roles: { coordination: @moi.id } }
    assert_response :not_found
    assert_equal({}, elsewhere.reload.workflow_roles)
  end
end
