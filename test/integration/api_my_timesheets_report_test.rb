require "test_helper"

# v2, « Mes heures » en lecture (GET /api/v1/my/timesheets/report), d'après la
# v1 (#747). Ce banc gèle : la plage (preset, dates libres qui priment, « tout »
# depuis ma première heure), la part facturée et ses volumes, le résumé par
# projet (Reporting seulement là où la porte s'ouvre), mes lignes seulement,
# sans projet au suivi du temps coupé ni autre hub, et le lien CSV sur la même plage.
class ApiMyTimesheetsReportTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Date.new(2026, 11, 18).in_time_zone.change(hour: 12)
    @moi = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @moi
    post switch_hub_path(@hub)
    @verger = projet("Verger")
  end

  def projet(nom, hub: @hub, suivi: true)
    p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @moi, time_tracking_enabled: suivi)
    p.project_memberships.find_or_create_by!(user: @moi)
    p
  end

  def heure(hours:, billable: true, worked_on: Date.current, project: @verger, user: @moi, beyond_package: false, rate_cents: nil, kilometers: 0)
    Recording.compose!(bucket: project, creator: user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on, beyond_package: beyond_package,
                                                 rate_cents: rate_cents, kilometers: kilometers, description: "Taille"))
  end

  def lire(**params)
    get "/api/v1/my/timesheets/report", params: params
    assert_response :success
    JSON.parse(response.body)["my_timesheets"]
  end

  test "par défaut l'année ; la part, les volumes, la valorisation ; mes lignes seulement, la plus récente d'abord" do
    a = heure(hours: 5, rate_cents: 5_000, worked_on: Date.new(2026, 3, 2))
    b = heure(hours: 1, beyond_package: true, worked_on: Date.new(2026, 11, 10), kilometers: 12)
    heure(hours: 2, billable: false, worked_on: Date.new(2026, 6, 1))
    heure(hours: 40, worked_on: Date.new(2025, 12, 31))
    heure(hours: 40, user: users(:two))
    heure(hours: 40, project: projet("Sans suivi", suivi: false))
    heure(hours: 40, project: projet("Ailleurs", hub: hubs(:catalunya)))

    r = lire
    assert_equal [ "2026-01-01", "2026-11-18", "year" ], r.values_at("from", "to", "preset")
    assert_equal 75, r.dig("ratio", "share")
    assert_equal [ 8.0, 5.0, 1.0, 2.0 ], r["ratio"].values_at("total_hours", "within_package_hours", "beyond_package_hours", "volunteer_hours")
    assert_equal 25_000, r.dig("ratio", "value_cents")
    assert_equal [ b.id, a.id ], [ r["entries"].first["id"], r["entries"].last["id"] ]
    assert_equal 3, r["entries"].size
    premiere = r["entries"].first
    assert_equal [ "2026-11-10", "beyond_package", 12, false, "Taille" ], premiere.values_at("worked_on", "nature", "kilometers", "kilometers_locked", "description")
    assert_equal({ "id" => @verger.id, "name" => "Verger" }, premiere["project"])
    assert_equal "/timesheets/#{b.id}/edit", premiere["edit_url"]
    assert premiere["trashable"]
    assert_equal "/api/v1/my/timesheets/export?from=2026-01-01&preset=year&to=2026-11-18", r["csv_url"]
  end

  test "une ligne reprise dans une note de frais : ni ses kilomètres ni la corbeille" do
    ligne = heure(hours: 2, kilometers: 30)
    ligne.recordable.update!(mileage_claim: MileageClaim.create!(
      hub: @hub, user: @moi, structure: structures(:semisto_asbl),
      period: Date.current.strftime("%Y-%m"), kilometers: 30, sequence_number: 1))
    entree = lire["entries"].first
    assert_equal [ true, false ], entree.values_at("kilometers_locked", "trashable")
  end

  test "l'export CSV : la plage demandée, mes lignes seulement, les colonnes de la v1" do
    heure(hours: 1.5, worked_on: Date.new(2026, 11, 3), beyond_package: true, kilometers: 12)
    heure(hours: 2, billable: false, worked_on: Date.new(2026, 10, 2))
    heure(hours: 9, user: users(:two))
    heure(hours: 9, project: projet("Ailleurs", hub: hubs(:catalunya)))

    get "/api/v1/my/timesheets/export", params: { preset: "month" }
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.headers["Content-Disposition"], "timesheets-2026-11-01-2026-11-18.csv"
    lignes = CSV.parse(response.body)
    assert_equal %w[Date Projet Heures Facturable Hors_forfait Kilometres Phase Description], lignes.first
    assert_equal [ [ "2026-11-03", "Verger", "1.5", "oui", "oui", "12", nil, "Taille" ] ], lignes.drop(1)

    get "/api/v1/my/timesheets/export", params: { preset: "year" }
    assert_equal 2, CSV.parse(response.body).size - 1
  end

  test "l'export CSV ne laisse passer aucune formule : projet, phase et note commencent par une apostrophe" do
    formule = projet("=HYPERLINK(\"https://exemple.org\";\"clic\")")
    ligne = heure(hours: 1, project: formule)
    ligne.recordable.update!(phase: "+SUM(1;2)", description: "@SUM(A1)")

    get "/api/v1/my/timesheets/export", params: { preset: "year" }
    cellules = CSV.parse(response.body).drop(1).first
    assert_equal "'=HYPERLINK(\"https://exemple.org\";\"clic\")", cellules[1]
    assert_equal [ "'+SUM(1;2)", "'@SUM(A1)" ], cellules.values_at(6, 7)
    assert_equal [ "1.0", "oui" ], cellules.values_at(2, 3)
  end

  test "le formulaire : les projets où je peux pointer, groupés par type ; mes lignes du jour" do
    potager = projet("Potager")
    projet("Sans suivi", suivi: false)
    projet("Ailleurs", hub: hubs(:catalunya))
    range = projet("Rangé")
    range.update_column(:status, "archived")
    du_jour = heure(hours: 2, project: potager, billable: false)
    heure(hours: 3, worked_on: Date.yesterday)

    get "/api/v1/my/timesheets/form"
    assert_response :success
    f = JSON.parse(response.body)["timesheet_form"]
    noms = f["groups"].flat_map { |g| g["projects"].map { |p| p["name"] } }
    assert_includes noms, "Potager"
    assert_includes noms, "Verger"
    assert_empty noms & [ "Sans suivi", "Ailleurs", "Rangé" ]
    assert_equal "2026-11-18", f["today"]
    assert_equal Timesheet::NOTE_MAX, f["note_max"]
    assert_equal SemistoDesigner::TIME_ENTRIES_URL, f["designer_url"]
    assert_equal [ { "id" => du_jour.id, "project" => "Potager", "hours" => 2.0, "nature" => "volunteer" } ], f["today_entries"]
  end

  test "saisir, corriger et jeter par l'API de l'écran : un refus nomme son champ" do
    origine = { "Origin" => "http://www.example.com" }
    post "/api/v1/timesheets", params: { project_id: @verger.id, worked_on: "2026-11-18", hours: "0", billable: false }, headers: origine
    assert_response :unprocessable_content
    assert_equal [ "hours" ], JSON.parse(response.body).dig("error", "fields")
    # Le libellé français de la colonne, comme la v1, jamais « Hours … ».
    assert_match(/\AHeures : /, JSON.parse(response.body).dig("error", "messages").first)

    post "/api/v1/timesheets", params: { project_id: @verger.id, worked_on: "2026-11-18", hours: "1.5", billable: false }, headers: origine
    assert_response :created
    id = JSON.parse(response.body).dig("recording", "id") || JSON.parse(response.body).dig("recordings", "id")
    id ||= Recording.where(recordable_type: "Timesheet").order(:id).last.id

    patch "/api/v1/timesheets/#{id}", params: { hours: "2.25" }, headers: origine
    assert_response :success
    assert_equal 2.25, lire["entries"].first["hours"]

    patch "/api/v1/timesheets/#{id}", params: { worked_on: "" }, headers: origine
    assert_response :unprocessable_content
    assert_equal [ "worked_on" ], JSON.parse(response.body).dig("error", "fields")
    assert_match(/\ADate : /, JSON.parse(response.body).dig("error", "messages").first)

    delete "/api/v1/recordings/#{id}", headers: origine
    assert_response :no_content
    assert_empty lire["entries"]
  end

  test "un preset, des dates libres qui priment, « tout » depuis ma première heure, une date illisible ignorée" do
    heure(hours: 1, worked_on: Date.new(2024, 5, 6))
    heure(hours: 2, worked_on: Date.new(2026, 11, 3))

    assert_equal [ "2026-11-01", "month" ], lire(preset: "month").values_at("from", "preset")
    assert_equal "2026-10-01", lire(preset: "quarter")["from"]
    tout = lire(preset: "all")
    assert_equal [ "2024-05-06", 3.0 ], [ tout["from"], tout.dig("ratio", "total_hours") ]
    libre = lire(from: "2026-11-01", to: "2026-11-05")
    assert_equal [ "2026-11-01", "2026-11-05", nil, 1 ], [ libre["from"], libre["to"], libre["preset"], libre["entries"].size ]
    assert_equal "2026-01-01", lire(from: "pas-une-date")["from"]
    # Au-delà de 128 caractères, `Date.iso8601` lève un ArgumentError nu : ignoré aussi.
    assert_equal [ "2026-01-01", "2026-11-18" ], lire(from: "1" * 300, to: "2" * 300).values_at("from", "to")
  end

  test "l'écran v1 ignore aussi une date de 300 caractères" do
    get "/my/timesheets", params: { ancienne: 1, to: "2" * 300 }
    assert_response :success
  end

  test "le Reporting ne s'offre pas sur un projet que je ne peux pas lire (un gabarit)" do
    gabarit = projet("Gabarit")
    gabarit.update_column(:is_template, true)
    heure(hours: 2, project: gabarit)
    heure(hours: 1)

    lignes = lire["by_project"].index_by { |p| p["name"] }
    assert_equal [ "Gabarit", "Verger" ], lignes.keys.sort
    assert_nil lignes["Gabarit"]["reporting_url"]
    assert_equal "/projects/#{@verger.id}/reporting", lignes["Verger"]["reporting_url"]
  end

  test "le résumé par projet, le plus chargé d'abord ; une période vide le dit sans 0 %" do
    potager = projet("Potager")
    heure(hours: 1)
    heure(hours: 3, project: potager, billable: false)

    r = lire
    assert_equal [ "Potager", "Verger" ], r["by_project"].map { |p| p["name"] }
    assert_equal [ 3.0, 0.0, 0.0, 3.0 ], r["by_project"].first.values_at("hours", "within_package_hours", "beyond_package_hours", "volunteer_hours")
    assert(r["by_project"].all? { |p| p.key?("reporting_url") })

    vide = lire(from: "2020-01-01", to: "2020-01-31")
    assert_nil vide.dig("ratio", "share")
    assert_empty vide["entries"]
  end

  test "sans projecto : 403 ; sans session : 401" do
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/timesheets/report", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    delete session_path
    get "/api/v1/my/timesheets/report"
    assert_response :unauthorized
  end
end
