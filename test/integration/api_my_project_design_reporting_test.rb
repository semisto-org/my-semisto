require "test_helper"

# v2, le reporting d'un projet de design (GET /api/v1/my/projects/:id/reporting/design).
# Ce que ce banc gèle :
# - les chiffres sont ceux de `Financio::ProjectReport`, l'objet de l'écran v1 :
#   l'offre acceptée (saisie à la main ici), le facturé et l'encaissé par
#   ventilation, la contribution à Semisto, les dépenses ventilées, ce que les
#   prestations laissent, l'alerte de perte ; puis le temps, réparti en
#   facturable, hors forfait et Semos, par personne, par phase et par mois ;
# - sans devis ni recette rattachée, la marge est inconnue (null), jamais une perte ;
# - la porte de la v1 (`readable_in_hub`) pour un projet de DESIGN seulement ;
#   les gestes (devis, « Projet interne ») ne sont offerts qu'à qui a accès au
#   projet (`peut_ecrire`), comme les formulaires de l'écran v1 ;
# - un jeton sans `projecto` : 403 avant la recherche ; sans session : 401.
class ApiMyProjectDesignReportingTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
  end

  def design(name, membres: [ @me ], access: "invite_only", **attrs)
    Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "design", creator: @other_one, access: access, design_phase: "implementation", **attrs)
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def read(project)
    get "/api/v1/my/projects/#{project.id}/reporting/design"
    assert_response :success
    JSON.parse(response.body)["project_design_reporting"]
  end

  test "l'argent : offre, facturé, encaissé, contribution, dépenses ventilées et ce que les prestations laissent" do
    p = design("Jardin-forêt comestible de Lise", design_quote_cents: 1_000_000)
    other = design("Autre chantier")
    @hub.revenues.create!(name: "Acompte", amount_excl_vat_cents: 400_000, contribution_cents: 60_000, vat_rate: "0", status: "received",
                          date: Date.current, allocations_attributes: [ { project_id: p.id, amount_cents: 400_000 } ])
    @hub.revenues.create!(name: "Solde", amount_excl_vat_cents: 200_000, vat_rate: "0", status: "confirmed",
                          date: Date.current, allocations_attributes: [ { project_id: p.id, amount_cents: 200_000 } ])
    e = @hub.expenses.create!(name: "Plants", supplier: "Pépinière Exemple", amount_excl_vat_cents: 30_000, invoice_date: Date.new(2026, 11, 3))
    e.allocations.create!(project: p, amount_cents: 20_000, note: "haie")
    e.allocations.create!(project: other, amount_cents: 10_000)

    report = Financio::ProjectReport.new(p)
    money = read(p)["argent"]
    assert_equal({ "source" => "manual", "cents" => 1_000_000 }, money["offre"].slice("source", "cents"))
    assert_equal 1_000_000, money["devis_cents"]
    assert_equal report.invoiced_cents, money["facture_cents"]
    assert_equal report.received_cents, money["encaisse_cents"]
    assert money["recettes_rattachees"]
    assert_equal 2, money["nombre_recettes"]
    assert_equal report.contribution_cents, money["contribution_cents"]
    assert_operator money["contribution_cents"], :>, 0
    assert_equal report.contribution_rate.round(1), money["contribution_taux"]
    assert_equal report.services_cents, money["prestations_cents"]
    assert_equal 20_000, money["depenses_cents"], "la part ventilée sur ce projet seulement"
    assert_equal [ { "nom" => "Plants", "fournisseur" => "Pépinière Exemple", "date" => "2026-11-03", "note" => "haie", "montant_cents" => 20_000 } ],
                 money["depenses"].map { _1.except("id") }
    assert_equal report.margin_base_cents, money["marge_base_cents"]
    assert_equal report.margin_cents, money["marge_cents"]
  end

  test "sans devis ni recette : la marge est inconnue, pas une perte ; pas d'offre" do
    p = design("Mare")
    money = read(p)["argent"]
    assert_nil money["offre"]
    assert_nil money["marge_cents"]
    assert_not money["recettes_rattachees"]
    assert_equal [], money["depenses"]
  end

  test "l'alerte de perte, comme la v1" do
    p = design("Verger", design_quote_cents: 100_000)
    e = @hub.expenses.create!(name: "Engins", amount_excl_vat_cents: 150_000, invoice_date: Date.current)
    e.allocations.create!(project: p, amount_cents: 150_000)
    assert_equal({ "niveau" => "loss", "pourcentage" => 150, "depenses_cents" => 150_000, "devis_cents" => 100_000 }, read(p).dig("argent", "alerte"))
    assert_nil read(design("Sain", design_quote_cents: 100_000)).dig("argent", "alerte")
  end

  test "le temps : facturable, hors forfait, Semos ; par personne, par phase, par mois ; par heure" do
    p = design("Haie fruitière", design_quote_cents: 500_000)
    financio_timesheet!(p, user: @me, hours: 6, on: Date.new(2026, 10, 12), phase: "Esquisse")
    financio_timesheet!(p, user: @me, hours: 2, on: Date.new(2026, 11, 3), beyond: true, phase: "Esquisse")
    financio_timesheet!(p, user: @other_one, hours: 4, on: Date.new(2026, 11, 4), billable: false)

    time = read(p)["temps"]
    assert_equal({ "label" => nil, "facturable" => 6.0, "hors_forfait" => 2.0, "semos" => 4.0, "total" => 12.0 }, time["heures"])
    assert_equal [ @me.full_name, @other_one.full_name ], time["par_personne"].map { _1["label"] }
    assert_equal [ "Esquisse", nil ], time["par_phase"].map { _1["label"] }
    assert_equal [ [ "2026-10", 6.0 ], [ "2026-11", 6.0 ] ], time["par_mois"].map { [ _1["label"], _1["total"] ] }
    report = Financio::ProjectReport.new(p)
    assert_equal report.per_hour_cents, time["par_heure_cents"]
    assert_nil time["taux_reference_cents"]
    assert_nil time["valeur_hors_forfait_cents"], "sans taux de référence, rien n'est valorisé"
  end

  test "les gestes : offerts à qui a accès au projet, pas au simple lecteur du hub" do
    member = design("Le mien")
    assert read(member).dig("projet", "peut_ecrire")
    assert_equal false, read(member).dig("projet", "interne")

    reader = design("Pas le mien", membres: [])
    body = read(reader)
    assert_equal false, body.dig("projet", "peut_ecrire"), "lisible (pas de projet secret), sans les gestes"

    internal = design("Interne", design_kind: "interne", design_quote_cents: 42_000)
    assert read(internal).dig("projet", "interne")
    assert_equal 42_000, read(internal).dig("projet", "devis_saisi_cents")
  end

  test "la porte : un projet qui n'est pas de design, la corbeille, un gabarit, un autre hub : 404" do
    circle = Current.set(user: @other_one, hub: @hub) { Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @other_one, access: "all_access") }
    discarded = design("Jeté")
    discarded.update_columns(status: "trashed")
    template = design("Gabarit")
    template.update_columns(is_template: true)
    [ circle, discarded, template ].each do |p|
      get "/api/v1/my/projects/#{p.id}/reporting/design"
      assert_response :not_found, p.name
    end

    elsewhere = hubs(:catalunya)
    elsewhere.memberships.find_or_create_by!(user: @other_one) { _1.role = "admin" }
    secret = Current.set(user: @other_one, hub: elsewhere) do
      Project.create!(hub: elsewhere, name: "Secret", kind: "design", creator: @other_one, access: "all_access", design_phase: "implementation")
    end
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{secret.id}/reporting/design", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "« Ses projets » ne lit que les siens" do
    memberships(:one_wallonie).update_column(:projects_access, "own")
    get "/api/v1/my/projects/#{design("Fermé", membres: []).id}/reporting/design"
    assert_response :not_found
  end

  test "un jeton sans projecto : 403 avant la recherche ; sans session : 401" do
    p = design("Verger")
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/reporting/design", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    reset!
    get "/api/v1/my/projects/#{p.id}/reporting/design"
    assert_response :unauthorized
  end

  test "le geste du devis passe par PATCH /projects/{id}, avec la garde de l'écran" do
    p = design("Flaya")
    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: "6 000" }, as: :json,
                                       headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal 600_000, p.reload.design_quote_cents
    assert_equal 600_000, read(p).dig("argent", "devis_cents")

    patch "/api/v1/projects/#{p.id}", params: { design_kind: "interne" }, as: :json,
                                       headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert read(p).dig("projet", "interne")

    reader = design("Pas le mien", membres: [])
    patch "/api/v1/projects/#{reader.id}", params: { design_quote_euros: "1" }, as: :json,
                                             headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_includes [ 403, 404 ], response.status
    assert_nil reader.reload.design_quote_cents
  end

  test "un devis illisible ou trop grand est refusé en 422, jamais en 500, et rien ne s'écrit" do
    p = design("Bornes", design_quote_cents: 100_000)
    headers = { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    [ "Infinity", "-Infinity", "NaN", "1e400", "12.345", "abc", "21 474 836,48", "99999999999999999999" ].each do |input|
      patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: input }, as: :json, headers: headers
      assert_response :unprocessable_entity, "#{input.inspect} devrait être refusé"
      assert_equal 100_000, p.reload.design_quote_cents, input
    end
    # Un nombre JSON infini n'existe pas en JSON ; un très grand nombre, si.
    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: 1e30 }, as: :json, headers: headers
    assert_response :unprocessable_entity

    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: "20 000 000,00" }, as: :json, headers: headers
    assert_response :success
    assert_equal Project::DESIGN_QUOTE_MAX_CENTS, p.reload.design_quote_cents

    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: "" }, as: :json, headers: headers
    assert_response :success
    assert_nil p.reload.design_quote_cents
  end
end
