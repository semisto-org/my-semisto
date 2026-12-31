require "test_helper"

# v2, l'onglet « Reporting » d'un projet (GET /api/v1/my/projects/:id/reporting).
# Ce que ce banc gèle :
# - les chiffres de l'écran v1 (`ReportingController#show`), calculés de la
#   même façon : le total des pointages actifs, le facturable dans le forfait,
#   le hors forfait (facturable aussi, #1242), le bénévole ; les trois
#   dernières natures s'additionnent au total ;
# - les recettes et dépenses de la compta (HT, ventilations par projet), tues
#   sur un projet de design (C2 : son propre rapport) ;
# - sur une session Academy : inscrits, encaissé, places par catégorie ;
# - les pointages du plus récent au plus ancien, avec leur nature ; un pointage
#   à la corbeille ne compte ni ne s'affiche ;
# - la porte de la v1 (`readable_in_hub`) : un projet sur invitation dont je ne
#   suis pas se lit (pas de projet secret) ; une session Academy dont je ne suis
#   pas, la corbeille, un gabarit, un hub qui n'est pas le mien : 404 ; avec
#   « Ses projets », seuls les miens ; un jeton
#   sans `projecto` : 403 ; sans session : 401.
class ApiMyProjectReportingTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
  end

  def project(name, members: [ @me ], hub: @hub, creator: @other_one, kind: "circle", **attrs)
    Current.set(user: creator, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: kind, creator: creator, access: "invite_only", **attrs)
      ([ creator ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      %w[message_board todoset].each { |k| p.install_tool!(kind: k, creator: creator) unless p.tools.exists?(kind: k) }
      p
    end
  end

  def clocking(project, hours:, billable:, beyond_package: false, who: @other_one, le: Date.current, description: nil, il_y_a: 0)
    Current.set(user: who, hub: project.hub) do
      Recording.compose!(bucket: project, creator: who, parent: nil,
                         recordable: Timesheet.new(user: who, hours: hours, billable: billable, beyond_package: beyond_package,
                                                   worked_on: le, description: description),
                         title: "temps").tap { |r| r.update_columns(created_at: il_y_a.minutes.ago) }
    end
  end

  def read(project)
    get "/api/v1/my/projects/#{project.id}/reporting"
    assert_response :success
    JSON.parse(response.body)["project_reporting"]
  end

  test "les quatre chiffres d'heures, comme l'écran v1, et les natures des pointages" do
    p = project("Verger des Sources", time_tracking_enabled: true)
    clocking(p, hours: 6, billable: true, description: "Taille", il_y_a: 30, le: Date.new(2026, 11, 2))
    clocking(p, hours: 2, billable: true, beyond_package: true, il_y_a: 20)
    clocking(p, hours: 1.5, billable: false, who: @me, il_y_a: 10)
    clocking(p, hours: 40, billable: true).update_columns(status: "trashed")

    body = read(p)
    assert_equal({ "total" => 9.5, "in_package" => 6.0, "beyond_package" => 2.0, "volunteers" => 1.5 }, body["hours"])
    assert body["time_tracking"]
    assert_equal "Verger des Sources", body.dig("project", "name")
    assert_equal({ "messages" => true, "tasks" => true, "documents" => false }, body["tabs"])

    rows = body["clockings"]
    assert_equal %w[benevole hors_forfait facturable], rows.map { _1["nature"] }, "du plus récent au plus ancien, sans le pointage jeté"
    assert_equal [ 1.5, 2.0, 6.0 ], rows.map { _1["hours"] }
    assert_equal @me.display_name, rows.first["person"]
    assert_equal({ "date" => "2026-11-02", "description" => "Taille" }, rows.last.slice("date", "description"))
    assert_nil rows.second["description"]
  end

  test "un projet sans pointage : des zéros et une liste vide ; le suivi coupé se dit" do
    p = project("Haie fruitière")
    body = read(p)
    assert_equal({ "total" => 0.0, "in_package" => 0.0, "beyond_package" => 0.0, "volunteers" => 0.0 }, body["hours"])
    assert_equal [], body["clockings"]
    assert_equal false, body["time_tracking"]
    assert_nil body["academy"]
  end

  test "les recettes et dépenses de la compta, HT et à la part du projet" do
    p = project("Mare")
    other = project("Autre chantier")
    e = @hub.expenses.create!(name: "Semences", amount_excl_vat_cents: 30_000, invoice_date: Date.current)
    e.allocations.create!(project: p, amount_cents: 10_000)
    e.allocations.create!(project: other, amount_cents: 20_000)
    @hub.revenues.create!(name: "Vente", amount_excl_vat_cents: 45_000, date: Date.current, project: p)

    assert_equal({ "expenses_cents" => 10_000, "revenues_cents" => 45_000 }, read(p)["finances"].slice("expenses_cents", "revenues_cents"))
  end

  test "un projet de design tait les deux tuiles de compta" do
    p = project("Jardin-forêt comestible de Lise", kind: "design")
    body = read(p)
    assert body.dig("project", "design")
    assert_nil body["finances"]
  end

  test "une session Academy : inscrits, encaissé, places par catégorie" do
    p = project("Formation taille", kind: "academy")
    list = Current.set(user: @other_one, hub: @hub) { p.install_tool!(kind: "participant_list", name: "Participants", creator: @other_one).root_recording }
    category = Recording.compose!(bucket: p, creator: @other_one, parent: list,
                                   recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30_000, quota: 12),
                                   title: "Plein tarif").recordable
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Test", email: "jeanne@exemple.org")
    registered = Recording.compose!(bucket: p, creator: @other_one, parent: list,
                                 recordable: Participant.new(contact_id: contact.id, participant_category_id: category.id,
                                                             status: "registered", source: "manual"),
                                 title: "Jeanne").recordable
    Payment.create!(participant: registered, kind: "deposit", amount_cents: 10_000, status: "paid", paid_at: Time.current)
    Payment.create!(participant: registered, kind: "balance", amount_cents: 20_000, status: "pending")

    academy = read(p)["academy"]
    assert_equal 1, academy["participants"]
    assert_equal 10_000, academy["collected_cents"], "seuls les paiements reçus"
    assert_equal 0, academy["memberships"]
    assert_equal [ { "label" => "Plein tarif", "taken" => category.spots_taken, "quota" => 12 } ], academy["categories"]
  end

  test "la porte de la v1 : un projet sur invitation dont je ne suis pas se lit" do
    p = project("Pépinière", members: [])
    assert_equal "Pépinière", read(p).dig("project", "name")
  end

  test "la porte de la v1 : Academy dont je ne suis pas, corbeille, gabarit : 404" do
    academy = project("Session fermée", kind: "academy", members: [])
    discarded = project("Jeté")
    discarded.update_columns(status: "trashed")
    template = project("Gabarit")
    template.update_columns(is_template: true)

    [ academy, discarded, template ].each do |p|
      get "/api/v1/my/projects/#{p.id}/reporting"
      assert_response :not_found, p.name
    end
  end

  test "« Ses projets » ne lit que les siens" do
    open = project("Ouvert", members: [], access: "all_access")
    memberships(:one_wallonie).update_column(:projects_access, "own")
    assert_equal "Ouvert", read(open).dig("project", "name"), "un projet tout le hub reste à moi"

    closed = project("Fermé", members: [])
    get "/api/v1/my/projects/#{closed.id}/reporting"
    assert_response :not_found
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    elsewhere = hubs(:catalunya)
    elsewhere.memberships.find_or_create_by!(user: @other_one) { _1.role = "admin" }
    p = project("Secret", hub: elsewhere, members: [], access: "all_access")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/reporting"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/reporting", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    p = project("Huerta", hub: hubs(:catalunya))
    assert_equal hubs(:catalunya).id, read(p).dig("project", "hub_id")
  end

  test "un jeton sans projecto : 403 avant la recherche ; sans session : 401" do
    p = project("Verger")
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/reporting", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    reset!
    get "/api/v1/my/projects/#{p.id}/reporting"
    assert_response :unauthorized
  end
end
