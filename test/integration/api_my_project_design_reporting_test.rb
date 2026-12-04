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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @moi
  end

  def design(nom, membres: [ @moi ], access: "invite_only", **attrs)
    Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "design", creator: @autre, access: access, design_phase: "implementation", **attrs)
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def lire(projet)
    get "/api/v1/my/projects/#{projet.id}/reporting/design"
    assert_response :success
    JSON.parse(response.body)["project_design_reporting"]
  end

  test "l'argent : offre, facturé, encaissé, contribution, dépenses ventilées et ce que les prestations laissent" do
    p = design("Jardin-forêt comestible de Lise", design_quote_cents: 1_000_000)
    autre = design("Autre chantier")
    @hub.revenues.create!(name: "Acompte", amount_excl_vat_cents: 400_000, contribution_cents: 60_000, vat_rate: "0", status: "received",
                          date: Date.current, allocations_attributes: [ { project_id: p.id, amount_cents: 400_000 } ])
    @hub.revenues.create!(name: "Solde", amount_excl_vat_cents: 200_000, vat_rate: "0", status: "confirmed",
                          date: Date.current, allocations_attributes: [ { project_id: p.id, amount_cents: 200_000 } ])
    e = @hub.expenses.create!(name: "Plants", supplier: "Pépinière Exemple", amount_excl_vat_cents: 30_000, invoice_date: Date.new(2026, 11, 3))
    e.allocations.create!(project: p, amount_cents: 20_000, note: "haie")
    e.allocations.create!(project: autre, amount_cents: 10_000)

    rapport = Financio::ProjectReport.new(p)
    argent = lire(p)["argent"]
    assert_equal({ "source" => "manual", "cents" => 1_000_000 }, argent["offre"].slice("source", "cents"))
    assert_equal 1_000_000, argent["devis_cents"]
    assert_equal rapport.invoiced_cents, argent["facture_cents"]
    assert_equal rapport.received_cents, argent["encaisse_cents"]
    assert argent["recettes_rattachees"]
    assert_equal 2, argent["nombre_recettes"]
    assert_equal rapport.contribution_cents, argent["contribution_cents"]
    assert_operator argent["contribution_cents"], :>, 0
    assert_equal rapport.contribution_rate.round(1), argent["contribution_taux"]
    assert_equal rapport.services_cents, argent["prestations_cents"]
    assert_equal 20_000, argent["depenses_cents"], "la part ventilée sur ce projet seulement"
    assert_equal [ { "nom" => "Plants", "fournisseur" => "Pépinière Exemple", "date" => "2026-11-03", "note" => "haie", "montant_cents" => 20_000 } ],
                 argent["depenses"].map { _1.except("id") }
    assert_equal rapport.margin_base_cents, argent["marge_base_cents"]
    assert_equal rapport.margin_cents, argent["marge_cents"]
  end

  test "sans devis ni recette : la marge est inconnue, pas une perte ; pas d'offre" do
    p = design("Mare")
    argent = lire(p)["argent"]
    assert_nil argent["offre"]
    assert_nil argent["marge_cents"]
    assert_not argent["recettes_rattachees"]
    assert_equal [], argent["depenses"]
  end

  test "l'alerte de perte, comme la v1" do
    p = design("Verger", design_quote_cents: 100_000)
    e = @hub.expenses.create!(name: "Engins", amount_excl_vat_cents: 150_000, invoice_date: Date.current)
    e.allocations.create!(project: p, amount_cents: 150_000)
    assert_equal({ "niveau" => "loss", "pourcentage" => 150, "depenses_cents" => 150_000, "devis_cents" => 100_000 }, lire(p).dig("argent", "alerte"))
    assert_nil lire(design("Sain", design_quote_cents: 100_000)).dig("argent", "alerte")
  end

  test "le temps : facturable, hors forfait, Semos ; par personne, par phase, par mois ; par heure" do
    p = design("Haie fruitière", design_quote_cents: 500_000)
    financio_timesheet!(p, user: @moi, hours: 6, on: Date.new(2026, 10, 12), phase: "Esquisse")
    financio_timesheet!(p, user: @moi, hours: 2, on: Date.new(2026, 11, 3), beyond: true, phase: "Esquisse")
    financio_timesheet!(p, user: @autre, hours: 4, on: Date.new(2026, 11, 4), billable: false)

    temps = lire(p)["temps"]
    assert_equal({ "label" => nil, "facturable" => 6.0, "hors_forfait" => 2.0, "semos" => 4.0, "total" => 12.0 }, temps["heures"])
    assert_equal [ @moi.full_name, @autre.full_name ], temps["par_personne"].map { _1["label"] }
    assert_equal [ "Esquisse", nil ], temps["par_phase"].map { _1["label"] }
    assert_equal [ [ "2026-10", 6.0 ], [ "2026-11", 6.0 ] ], temps["par_mois"].map { [ _1["label"], _1["total"] ] }
    rapport = Financio::ProjectReport.new(p)
    assert_equal rapport.per_hour_cents, temps["par_heure_cents"]
    assert_nil temps["taux_reference_cents"]
    assert_nil temps["valeur_hors_forfait_cents"], "sans taux de référence, rien n'est valorisé"
  end

  test "les gestes : offerts à qui a accès au projet, pas au simple lecteur du hub" do
    membre = design("Le mien")
    assert lire(membre).dig("projet", "peut_ecrire")
    assert_equal false, lire(membre).dig("projet", "interne")

    lecteur = design("Pas le mien", membres: [])
    corps = lire(lecteur)
    assert_equal false, corps.dig("projet", "peut_ecrire"), "lisible (pas de projet secret), sans les gestes"

    interne = design("Interne", design_kind: "interne", design_quote_cents: 42_000)
    assert lire(interne).dig("projet", "interne")
    assert_equal 42_000, lire(interne).dig("projet", "devis_saisi_cents")
  end

  test "la porte : un projet qui n'est pas de design, la corbeille, un gabarit, un autre hub : 404" do
    cercle = Current.set(user: @autre, hub: @hub) { Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @autre, access: "all_access") }
    jete = design("Jeté")
    jete.update_columns(status: "trashed")
    gabarit = design("Gabarit")
    gabarit.update_columns(is_template: true)
    [ cercle, jete, gabarit ].each do |p|
      get "/api/v1/my/projects/#{p.id}/reporting/design"
      assert_response :not_found, p.name
    end

    ailleurs = hubs(:catalunya)
    ailleurs.memberships.find_or_create_by!(user: @autre) { _1.role = "admin" }
    secret = Current.set(user: @autre, hub: ailleurs) do
      Project.create!(hub: ailleurs, name: "Secret", kind: "design", creator: @autre, access: "all_access", design_phase: "implementation")
    end
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{secret.id}/reporting/design", headers: { "X-Hub-Id" => ailleurs.id.to_s }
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
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/reporting/design", headers: { "Authorization" => "Bearer #{jeton}" }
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
    assert_equal 600_000, lire(p).dig("argent", "devis_cents")

    patch "/api/v1/projects/#{p.id}", params: { design_kind: "interne" }, as: :json,
                                       headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert lire(p).dig("projet", "interne")

    lecteur = design("Pas le mien", membres: [])
    patch "/api/v1/projects/#{lecteur.id}", params: { design_quote_euros: "1" }, as: :json,
                                             headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_includes [ 403, 404 ], response.status
    assert_nil lecteur.reload.design_quote_cents
  end

  test "un devis illisible ou trop grand est refusé en 422, jamais en 500, et rien ne s'écrit" do
    p = design("Bornes", design_quote_cents: 100_000)
    entetes = { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    [ "Infinity", "-Infinity", "NaN", "1e400", "12.345", "abc", "21 474 836,48", "99999999999999999999" ].each do |saisie|
      patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: saisie }, as: :json, headers: entetes
      assert_response :unprocessable_entity, "#{saisie.inspect} devrait être refusé"
      assert_equal 100_000, p.reload.design_quote_cents, saisie
    end
    # Un nombre JSON infini n'existe pas en JSON ; un très grand nombre, si.
    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: 1e30 }, as: :json, headers: entetes
    assert_response :unprocessable_entity

    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: "20 000 000,00" }, as: :json, headers: entetes
    assert_response :success
    assert_equal Project::DESIGN_QUOTE_MAX_CENTS, p.reload.design_quote_cents

    patch "/api/v1/projects/#{p.id}", params: { design_quote_euros: "" }, as: :json, headers: entetes
    assert_response :success
    assert_nil p.reload.design_quote_cents
  end
end
