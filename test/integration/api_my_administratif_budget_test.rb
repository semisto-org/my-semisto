require "test_helper"

# v2 (A22) : le budget annuel d'une structure (`/api/v1/my/administratif/budget`),
# pour l'écran React `/app/administration/budget`. Mêmes chiffres et mêmes gestes
# que l'écran v1 (`administratio/budget`) : les lignes et les notes pour toute
# la lentille tant que le budget est un brouillon, l'approbation pour les admins
# du hub ; un budget ou une ligne d'un autre hub n'existe pas.
class ApiMyAdministratifBudgetTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @membre = users(:two) # simple membre de wallonie
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @membre, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @annee = Date.current.year
    Current.user = @admin
    @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "8000", vat_rate: "21", status: "received",
                          date: Date.new(@annee - 1, 3, 1), category: "Formations", pole: @academy, structure: @structure)
    @hub.expenses.create!(name: "Imprévu", amount_excl_vat_euros: "300", vat_rate: "21", status: "paid",
                          invoice_date: Date.new(@annee, 1, 2), category: "Réparations", pole_ids: [ @academy.id ], structure: @structure)
    Current.reset
  end

  def connecter(user = @admin)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administratif/budget", params: { structure_id: @structure.id, annee: @annee }.merge(params)
    assert_response :success
    JSON.parse(response.body)["administratif_budget"]
  end

  def geste(verbe, chemin, params = {})
    send(verbe, "/api/v1/my/administratif/budget#{chemin}", params: params, as: :json, headers: ORIGINE)
    JSON.parse(response.body)
  end

  def creer(preremplir: true) = geste(:post, "", { structure_id: @structure.id, annee: @annee, preremplir: preremplir })
  def budget = @hub.budgets.find_by!(structure: @structure, year: @annee)
  def rangees(vue, sens) = vue.dig("budget", "sections").find { |s| s["cle"] == sens }["lignes"]

  test "pas encore de budget : la coquille, les années, les deux façons de le créer" do
    connecter
    l = lire
    assert l["barre"] && l["contexte"]
    assert_equal [ @structure.id, @annee, true ], [ l.dig("structure", "id"), l["annee"], l["admin"] ]
    assert_includes l["annees"], @annee + 1
    assert_nil l["budget"]
    assert_match "Pré-remplir avec le réalisé #{@annee - 1}", l.dig("vide", "preremplir")
    assert_not_includes response.body, "—"
  end

  test "l'échéancier ouvre le budget de l'année dans l'écran v2 ; l'API lit aussi `year`" do
    connecter
    get "/api/v1/my/administratif/echeancier", params: { structure_id: @structure.id, exercice: @annee }
    assert_response :success
    liens = response.body.scan(%r{"lien":"(/app/administration/budget\?[^"]*)"}).flatten
    assert liens.any?, "un lien d'échéance vers le budget v2"
    assert_match(/year=#{@annee + 1}/, liens.first)
    get "/api/v1/my/administratif/budget", params: { structure_id: @structure.id, year: @annee + 1 }
    assert_equal @annee + 1, JSON.parse(response.body).dig("administratif_budget", "annee")
  end

  test "pré-remplir, puis le suivi contre le réalisé et le hors budget" do
    connecter
    r = creer
    assert_response :success
    assert_equal "Budget pré-rempli avec le réalisé #{@annee - 1}.", r["message"]
    recette = rangees(r["budget"], "revenue").first
    assert_equal [ "Formations", "Academy", 800_000, false ], recette.values_at("categorie", "pole_libelle", "budget_cents", "hors_budget")
    imprevu = rangees(r["budget"], "expense").find { |x| x["hors_budget"] }
    assert_equal [ "Réparations", 0, 30_000, 30_000, true ], imprevu.values_at("categorie", "budget_cents", "realise_cents", "budgeter_cents", "defavorable")
    assert_equal({ "lignes" => true, "notes" => true, "preremplir" => true, "approuver" => true, "retirer" => false }, r.dig("budget", "budget", "gestes"))
    assert_equal "draft", r.dig("budget", "budget", "statut", "cle")

    l = lire
    assert_equal budget.id, l.dig("budget", "id")
    assert_equal 30_000, l.dig("budget", "indicateurs").find { |i| i["cle"] == "expenses" }["realise_cents"]
  end

  test "les lignes : ajouter, corriger le montant (lu comme partout), retirer" do
    connecter
    creer(preremplir: false)
    r = geste(:post, "/#{budget.id}/lignes", { sens: "expense", pole_id: @academy.id, categorie: "Réparations", montant: "1.234,50" })
    assert_response :success
    ligne = BudgetLine.find(r["ligne_id"])
    assert_equal 123_450, ligne.amount_cents
    assert_equal "Ligne ajoutée.", r["message"]
    assert_empty rangees(r["budget"], "expense").select { |x| x["hors_budget"] }

    %w[1.234 12,345 abc -5].each do |illisible|
      r = geste(:patch, "/lignes/#{ligne.id}", { montant: illisible })
      assert_response :unprocessable_content
      assert_equal "invalid_amount", r.dig("error", "code"), illisible
    end
    assert_equal 123_450, ligne.reload.amount_cents
    geste(:post, "/#{budget.id}/lignes", { sens: "expense", montant: "" })
    assert_response :unprocessable_content

    r = geste(:patch, "/lignes/#{ligne.id}", { montant: "9 000,50" })
    assert_equal 900_050, ligne.reload.amount_cents
    assert_equal [ "Réparations", @academy.id ], [ ligne.category, ligne.pole_id ], "seules les clés envoyées changent"

    r = geste(:delete, "/lignes/#{ligne.id}")
    assert_response :success
    assert_not BudgetLine.exists?(ligne.id)
    assert rangees(r["budget"], "expense").any? { |x| x["hors_budget"] }
  end

  test "approuvé par l'AG, le budget se fige ; retirer l'approbation le rend modifiable" do
    connecter
    creer
    ligne = budget.lines.first
    r = geste(:patch, "/#{budget.id}/approbation", { assemblee_id: "" })
    assert_response :unprocessable_content
    assert budget.reload.draft?

    ag = @hub.general_assemblies.create!(held_on: Date.new(@annee, 3, 15), structure: @structure, title: "AG ordinaire")
    assert_equal [ { "cle" => ag.id.to_s, "libelle" => "AG ordinaire" } ], lire.dig("budget", "approbation", "assemblees")
    r = geste(:patch, "/#{budget.id}/approbation", { assemblee_id: ag.id })
    assert_response :success
    assert budget.reload.approved?
    assert_equal({ "lignes" => false, "notes" => false, "preremplir" => false, "approuver" => false, "retirer" => true }, r.dig("budget", "budget", "gestes"))
    assert_match "AG ordinaire", r.dig("budget", "budget", "bandeau", "titre")

    r = geste(:patch, "/lignes/#{ligne.id}", { montant: "1" })
    assert_equal "budget_approved", r.dig("error", "code")
    r = geste(:delete, "/lignes/#{ligne.id}")
    assert_equal "budget_approved", r.dig("error", "code")
    r = geste(:patch, "/#{budget.id}", { notes: "x" })
    assert_equal "budget_approved", r.dig("error", "code")
    r = creer
    assert_equal "budget_approved", r.dig("error", "code")
    assert BudgetLine.exists?(ligne.id)
    r = creer(preremplir: false)
    assert_response :unprocessable_content
    assert_equal "already_exists", r.dig("error", "code")
    assert_not_includes response.body, "Budget créé."

    r = geste(:delete, "/#{budget.id}/approbation")
    assert_response :success
    assert budget.reload.draft?
    geste(:patch, "/#{budget.id}", { notes: "Hypothèse prudente" })
    assert_equal "Hypothèse prudente", budget.reload.notes
  end

  test "un membre ajuste les lignes mais n'approuve pas (403)" do
    connecter(@membre)
    creer
    l = lire
    assert_not l["admin"]
    assert_equal({ "lignes" => true, "notes" => true, "preremplir" => true, "approuver" => false, "retirer" => false }, l.dig("budget", "gestes"))
    assert l.dig("budget", "approbation", "admins_seulement")
    ag = @hub.general_assemblies.create!(held_on: Date.new(@annee, 3, 15), structure: @structure)
    r = geste(:patch, "/#{budget.id}/approbation", { assemblee_id: ag.id })
    assert_response :forbidden
    assert_equal "forbidden", r.dig("error", "code")
    budget.approve!(ag)
    geste(:delete, "/#{budget.id}/approbation")
    assert_response :forbidden
    assert budget.reload.approved?
  end

  test "isolation : budget, ligne, pôle, structure ou AG d'un autre hub" do
    autre = hubs(:catalunya)
    structure = autre.structures.first || autre.structures.create!(name: "Structure Exemple")
    etranger = Budget.for(structure, @annee).tap(&:save!)
    ligne_etrangere = etranger.lines.create!(kind: "expense", amount_cents: 100)
    pole_etranger = autre.poles.create!(label: "Ailleurs", canonical_key: "ailleurs", position: 0)
    connecter
    geste(:patch, "/#{etranger.id}", { notes: "x" })
    assert_response :not_found
    geste(:post, "/#{etranger.id}/lignes", { sens: "expense", montant: "1" })
    assert_response :not_found
    geste(:delete, "/lignes/#{ligne_etrangere.id}")
    assert_response :not_found
    assert BudgetLine.exists?(ligne_etrangere.id)

    l = lire(structure_id: structure.id)
    assert_equal @structure.id, l.dig("structure", "id")
    geste(:post, "", { structure_id: structure.id, annee: @annee, preremplir: true })
    assert_response :not_found
    assert_nil @hub.budgets.find_by(year: @annee), "la structure par défaut n'est pas touchée"

    creer(preremplir: false)
    geste(:post, "/#{budget.id}/lignes", { sens: "expense", pole_id: pole_etranger.id, montant: "1" })
    assert_response :unprocessable_content
    ag = autre.general_assemblies.create!(structure: structure, held_on: Date.new(@annee, 6, 13))
    geste(:patch, "/#{budget.id}/approbation", { assemblee_id: ag.id })
    assert_response :unprocessable_content
    assert budget.reload.draft?
  end

  test "sans la lentille : 403 ; écrire exige la même origine" do
    InterfaceGrant.where(user: @membre).delete_all
    connecter(@membre)
    get "/api/v1/my/administratif/budget"
    assert_response :forbidden
    sign_out rescue nil

    connecter
    post "/api/v1/my/administratif/budget", params: { structure_id: @structure.id, annee: @annee }, as: :json
    assert_response :forbidden
    assert_nil @hub.budgets.find_by(structure: @structure, year: @annee)
  end
end
