require "test_helper"

# #1139 — LES HEURES PAR L'API, ET LA NOTE AVEC.
#
# « Nova doit pouvoir écrire la même note qu'une personne. » L'écriture existait
# déjà (`BUILDERS["Timesheet"]` passe `description` depuis le premier jour) ; ce
# qui manquait, c'est la RELECTURE — le sérialiseur ne rendait rien de la ligne,
# si bien qu'un client pouvait poser « Semisto Day » sans jamais pouvoir vérifier
# qu'il l'avait fait. Une écriture qu'on ne peut pas relire n'est pas terminée.
#
# Rien d'écrit à part : la ligne passe par `POST /api/v1/recordings`, l'endpoint
# polymorphe de la spine, comme tout recordable.
class ApiTimesheetsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle",
                               creator: @user, time_tracking_enabled: true)
  end

  def pointer_par_jeton!(description:, hours: "6")
    post "/api/v1/recordings",
         params: { type: "Timesheet", project_id: @project.id, user_id: @user.id,
                   worked_on: Date.current.to_s, hours: hours, billable: true,
                   description: description, title: "Nova — #{hours} h" },
         headers: @auth
  end

  test "la création accepte la note et la pose sur la ligne" do
    assert_difference -> { Timesheet.count }, 1 do
      pointer_par_jeton!(description: "Semisto Day")
    end

    assert_response :created
    assert_equal "Semisto Day", Timesheet.order(:created_at).last.description
  end

  test "la lecture renvoie la note — et le reste de la ligne" do
    pointer_par_jeton!(description: "Semisto Day")
    assert_response :created
    id = JSON.parse(response.body)["recording"]["id"]

    get "/api/v1/recordings/#{id}", headers: @auth
    assert_response :success

    ligne = JSON.parse(response.body).dig("recording", "timesheet")
    assert_not_nil ligne, "un recording Timesheet doit porter son bloc `timesheet`"
    assert_equal "Semisto Day", ligne["description"]
    assert_equal Date.current.to_s, ligne["worked_on"]
    assert_equal 6.0, ligne["hours"]
    assert_equal true, ligne["billable"]
    assert_equal @user.id, ligne["user_id"]
  end

  test "le bloc `timesheet` ne se pose QUE sur les recordings Timesheet" do
    board = Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: "Board")

    get "/api/v1/recordings/#{board.id}", headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["recording"].key?("timesheet")
  end

  # La borne du modèle vaut pour le jeton comme pour le tiroir : `compose!`
  # valide le recordable neuf, donc une tirade est refusée avant toute écriture.
  test "une note trop longue est refusée, et rien n'est écrit" do
    assert_no_difference -> { Timesheet.count } do
      pointer_par_jeton!(description: "x" * (Timesheet::NOTE_MAX + 1))
    end

    assert_response :unprocessable_content
  end

  test "le schéma OpenAPI documente la note de la ligne" do
    bloc = OpenapiGenerator.call.dig("components", "schemas", "Recording", "properties", "timesheet")

    assert_not_nil bloc, "le bloc `timesheet` doit être documenté dans le schéma Recording"
    assert_equal Timesheet::NOTE_MAX, bloc.dig("properties", "description", "maxLength")
  end

  # ── ISC-1238 (#1242) — les heures hors forfait par l'API ───────────────────

  test "la création accepte `beyond_package`, et la lecture le rend" do
    post "/api/v1/recordings",
         params: { type: "Timesheet", project_id: @project.id, user_id: @user.id,
                   worked_on: Date.current.to_s, hours: "4", billable: true, beyond_package: true,
                   title: "Nova — 4 h" },
         headers: @auth
    assert_response :created

    id = JSON.parse(response.body)["recording"]["id"]
    assert Timesheet.order(:created_at).last.beyond_package?

    get "/api/v1/recordings/#{id}", headers: @auth
    ligne = JSON.parse(response.body).dig("recording", "timesheet")
    assert_equal true, ligne["beyond_package"]
    assert_equal true, ligne["billable"], "le hors-forfait qualifie une heure facturable, il ne l'exclut pas"
  end

  test "sans `beyond_package`, la ligne n'est pas hors forfait" do
    pointer_par_jeton!(description: "Semisto Day")
    assert_response :created

    id = JSON.parse(response.body)["recording"]["id"]
    get "/api/v1/recordings/#{id}", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("recording", "timesheet", "beyond_package")
  end

  # L'écriture d'API ne CORRIGE pas une contradiction en silence : un client qui
  # demande du hors-forfait sur du Semos l'apprend, avec la phrase du modèle.
  test "hors forfait sans facturable est un 422 qui s'explique" do
    assert_no_difference -> { Timesheet.count } do
      post "/api/v1/recordings",
           params: { type: "Timesheet", project_id: @project.id, user_id: @user.id,
                     worked_on: Date.current.to_s, hours: "4", billable: false, beyond_package: true,
                     title: "Nova — 4 h" },
           headers: @auth
    end

    assert_response :unprocessable_content
    corps = JSON.parse(response.body)
    assert_equal "invalid", corps.dig("error", "code")
    assert_match(/facturable/, Array(corps.dig("error", "messages")).join(" "))
  end

  test "`/my/timesheets` expose la nature complète de chaque ligne" do
    post "/api/v1/recordings",
         params: { type: "Timesheet", project_id: @project.id, user_id: @user.id,
                   worked_on: Date.current.to_s, hours: "4", billable: true, beyond_package: true,
                   title: "Nova — 4 h" },
         headers: @auth
    assert_response :created

    get "/api/v1/my/timesheets", headers: @auth
    assert_response :success

    ligne = JSON.parse(response.body)["timesheets"].first
    assert_equal true, ligne["beyond_package"]
    assert_equal true, ligne["billable"]
    # Le total ne SOUSTRAIT pas les heures hors forfait : elles sont travaillées.
    assert_equal 4.0, JSON.parse(response.body)["total_hours"]
  end

  test "l'OpenAPI généré montre `beyond_package`, en lecture et en écriture" do
    spec = OpenapiGenerator.call

    lecture = spec.dig("components", "schemas", "Recording", "properties", "timesheet", "properties", "beyond_package")
    assert_not_nil lecture, "la lecture doit documenter `beyond_package`"
    assert_equal "boolean", lecture["type"]

    ecriture = spec.dig("paths", "/recordings", "post", "parameters").find { |p| p["name"] == "beyond_package" }
    assert_not_nil ecriture, "l'écriture doit documenter `beyond_package`"
    assert_match(/billable/, ecriture["description"])
  end

  # La garde de la corbeille vaut à l'API comme à l'écran : un jeton n'ouvre
  # pas ce qu'un formulaire refuse.
  test "un jeton ne supprime que ses propres heures, et jamais une ligne remboursée" do
    pointer_par_jeton!(description: "à moi")
    rec = Recording.find(JSON.parse(response.body).dig("recording", "id"))

    membre = users(:two)
    @project.project_memberships.find_or_create_by!(user: membre)
    jeton = ApiToken.create!(user: membre, hub: @hub, name: "test membre")
    delete "/api/v1/recordings/#{rec.id}", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "not_trashable", JSON.parse(response.body).dig("error", "code")
    assert_equal "active", rec.reload.status

    rec.recordable.update!(mileage_claim: MileageClaim.create!(
      hub: @hub, user: @user, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))
    delete "/api/v1/recordings/#{rec.id}", headers: @auth
    assert_response :forbidden
    assert_equal "active", rec.reload.status

    rec.recordable.update!(mileage_claim: nil)
    delete "/api/v1/recordings/#{rec.id}", headers: @auth
    assert_response :no_content
    assert_equal "trashed", rec.reload.status
  end
end
