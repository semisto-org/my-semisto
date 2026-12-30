require "test_helper"

# v2 (A21) : les exercices d'une structure (`/api/v1/my/administratif/exercices`),
# pour l'écran React `/app/administration/fiscal-years`. Mêmes chiffres, mêmes
# contrôles et mêmes gestes que l'écran v1 (`administratio/fiscal_years`) ;
# la garde est la lentille administratio du hub, les gestes sont réservés aux
# admins du hub ; un exercice d'un autre hub n'existe pas.
class ApiMyAdministratifExercicesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @membre = users(:two) # simple membre de wallonie
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @membre, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    Current.user = @admin
    @terreau = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21", structure: @structure,
                                     status: "processing", invoice_date: Date.new(2025, 3, 2))
    Current.reset
  end

  def connecter(user = @admin)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administratif/exercices", params: params
    assert_response :success
    JSON.parse(response.body)["administratif_exercices"]
  end

  def y2025 = FiscalYear.find_by!(structure: @structure, starts_on: Date.new(2025, 1, 1))

  def fiche(fy = y2025)
    get "/api/v1/my/administratif/exercices/#{fy.id}"
    assert_response :success
    JSON.parse(response.body)["exercice"]
  end

  def geste(verbe, nom, params = {}, fy = y2025)
    send(verbe, "/api/v1/my/administratif/exercices/#{fy.id}/#{nom}", params: params, as: :json, headers: ORIGINE)
    JSON.parse(response.body)
  end

  test "la liste : les exercices de la structure, créés à la demande, chiffrés, avec la coquille" do
    connecter
    l = lire(structure_id: @structure.id)
    assert l["barre"] && l["contexte"]
    assert_equal @structure.id, l.dig("structure", "id")
    assert l["admin"]
    # Le sous-titre et la note de la liste v1 : les comptes de la structure, et la règle des exercices civils.
    assert_equal "Les comptes de #{@structure.name}, exercice par exercice : on contrôle, puis on clôture.", l["sous_titre"]
    assert_equal I18n.t("administratio.fiscal_years.index_hint"), l["aide"]
    ligne = l["exercices"].find { |e| e["annee"] == 2025 }
    assert_equal [ "Exercice 2025", "to_close", 10_000 ], [ ligne["libelle"], ligne.dig("etat", "cle"), ligne["depenses_cents"] ]
    assert_equal "current", l["exercices"].first.dig("etat", "cle")
  end

  test "la fiche : bilan, contrôles, comptes annuels, annexe, approbation, gestes de l'admin" do
    connecter
    lire
    f = fiche
    assert_equal 10_000, f.dig("chiffres", "depenses_cents")
    assert_equal [ "missing_documents_expenses" ], f["controles"].map { |c| c["cle"] }
    controle = f["controles"].first
    assert_not controle["bloquant"]
    assert_equal "Terreau", controle.dig("elements", 0, "libelle")
    assert_equal "/app/administration/expenses?exercice=2025&piece=#{@terreau.id}&structure_id=#{@structure.id}", controle.dig("elements", 0, "url")
    assert f["cloturable"]
    assert_equal 12_100, f.dig("dettes", "total_cents")
    assert_equal "/administratio/fiscal-years/#{y2025.id}/accounts", f.dig("comptes_annuels", "pdf", "url")
    assert_equal "Dépenses", f.dig("comptes_annuels", "etats", 0, "libelle")
    # Les dettes fournisseurs (121,00) et les liquidités sont calculées, jamais saisies ; l'état au modèle légal
    # range la dépense dans sa rubrique.
    postes = f.dig("annexe", "patrimoine").flat_map { |c| c["postes"] }.index_by { |p| p["cle"] }
    assert_equal [ true, 12_100 ], [ postes["dettes_fournisseurs"]["calcule"], postes["dettes_fournisseurs"]["cents"] ]
    assert postes["liquidites"]["calcule"]
    assert_equal "to_close", f.dig("approbation", "etape")
    assert_equal({ "cloturer" => true, "rouvrir" => false, "annexe" => true, "approbation" => false }, f["gestes"])
    assert_includes f.dig("confirmations", "cloturer"), "Clôturer l'exercice 2025"
    assert_not_includes response.body, "—"
  end

  test "les comptes annuels au modèle légal rangent dépenses et recettes par rubrique, le PDF est un projet tant que l'exercice est ouvert" do
    Current.user = @admin
    @hub.expenses.create!(name: "Marchandises", amount_excl_vat_euros: "100", vat_rate: "21", structure: @structure,
                          expense_type: "merchandise", status: "processing", invoice_date: Date.new(2025, 4, 2))
    @hub.revenues.create!(name: "Cotisations 2025", category: "Cotisations", amount_excl_vat_cents: 30_000, vat_rate: "0", structure: @structure,
                          status: "received", date: Date.new(2025, 2, 1), received_at: Date.new(2025, 2, 1))
    Current.reset
    connecter
    lire
    etats = fiche.dig("comptes_annuels", "etats").index_by { |e| e["cle"] }
    ligne = ->(sorte, rubrique) { etats[sorte]["lignes"].find { |l| l["libelle"] == I18n.t("administratio.fiscal_years.pdf.rubrics.#{rubrique}") } }
    assert_equal 10_000, ligne.call("expenses", "marchandises")["cents"]
    assert_equal 30_000, ligne.call("revenues", "cotisations")["cents"]
    assert_equal I18n.t("administratio.fiscal_years.download_draft"), fiche.dig("comptes_annuels", "pdf", "libelle")
    assert fiche["gestes"]["annexe"]
  end

  test "clôturer, puis rouvrir avec un motif ; la pièce de l'exercice clôturé est figée" do
    connecter
    lire
    r = geste(:post, "cloturer")
    assert_response :success
    assert_equal "closed", r.dig("exercice", "etat", "cle")
    assert_match "clôturé", r["message"]
    assert r.dig("exercice", "cloture", "sceau")
    assert_equal 10_000, r.dig("exercice", "chiffres", "depenses_cents")
    assert_nil r.dig("exercice", "controles")
    assert_equal({ "cloturer" => false, "rouvrir" => true, "annexe" => false, "approbation" => true }, r.dig("exercice", "gestes"))
    assert_raises(ActiveRecord::RecordInvalid) { @terreau.reload.update!(name: "Autre") }

    r = geste(:post, "cloturer")
    assert_equal "already_closed", r.dig("error", "code")

    r = geste(:post, "rouvrir", { motif: " " })
    assert_response :unprocessable_content
    assert_equal "reopen_reason_required", r.dig("error", "code")
    assert y2025.reload.closed?

    r = geste(:post, "rouvrir", { motif: "Facture oubliée" })
    assert_response :success
    assert y2025.reload.open?
    assert_equal %w[closed reopened], r.dig("exercice", "journal").map { |e| e["action"] }
    assert_equal "Facture oubliée", r.dig("exercice", "journal", 1, "motif")
  end

  test "un contrôle bloquant empêche la clôture" do
    Current.user = @admin
    @hub.expenses.create!(name: "Prévue", amount_excl_vat_euros: "10", vat_rate: "21", status: "planned", invoice_date: Date.new(2025, 5, 1), structure: @structure)
    Current.reset
    connecter
    lire
    f = fiche
    assert_not f["cloturable"]
    assert f["controles"].find { |c| c["cle"] == "planned_expenses" }["bloquant"]
    r = geste(:post, "cloturer")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_not_closable", r.dig("error", "code")
    assert y2025.reload.open?
  end

  test "l'annexe : saisie en euros tant qu'il est ouvert, figée une fois clôturé" do
    connecter
    lire
    r = geste(:patch, "annexe", { annexe: { informations: "Un bail de dix ans.", patrimoine: { machines: "1.234,50" } } })
    assert_response :success
    assert_equal "Annexe enregistrée.", r["message"]
    poste = r.dig("exercice", "annexe", "patrimoine", 0, "postes").find { |p| p["cle"] == "machines" }
    assert_equal 123_450, poste["cents"]
    assert_equal 123_450, y2025.reload.annex_patrimoine["machines"]
    avoirs = fiche.dig("comptes_annuels", "patrimoine").find { |c| c["cle"] == "avoirs" }
    machines = avoirs["lignes"].find { |l| l["libelle"] == I18n.t("administratio.fiscal_years.pdf.patrimoine_items.machines") }
    assert_equal 123_450, machines["cents"]

    %w[1.234 12,345 abc].each do |illisible|
      r = geste(:patch, "annexe", { annexe: { patrimoine: { machines: illisible } } })
      assert_response :unprocessable_content
      assert_equal [ "invalid_amount", [ "machines" ] ], [ r.dig("error", "code"), r.dig("error", "champs") ]
    end
    assert_equal 123_450, y2025.reload.annex_patrimoine["machines"]
    geste(:patch, "annexe", { annexe: { patrimoine: { machines: "1.234.567" } } })
    assert_equal 123_456_700, y2025.reload.annex_patrimoine["machines"]

    geste(:post, "cloturer")
    r = geste(:patch, "annexe", { annexe: { informations: "Autre" } })
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed_annex", r.dig("error", "code")
  end

  test "l'approbation : seulement clôturé, par une AG de la structure tenue après la fin" do
    connecter
    lire
    ag = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13), title: "AG ordinaire 2026")
    r = geste(:patch, "approbation", { approbation: { assemblee_id: ag.id } })
    assert_equal "fiscal_year_approve_open", r.dig("error", "code")

    geste(:post, "cloturer")
    f = fiche
    assert_equal "to_approve", f.dig("approbation", "etape")
    assert_equal [ { "cle" => ag.id.to_s, "libelle" => "AG ordinaire 2026" } ], f.dig("approbation", "assemblees")

    r = geste(:patch, "approbation", { approbation: { assemblee_id: ag.id, decharge_accordee: "1", depose_le: "2026-06-01" } })
    assert_response :unprocessable_content
    assert_equal "invalid", r.dig("error", "code")

    r = geste(:patch, "approbation", { approbation: { assemblee_id: ag.id, decharge_accordee: "1", depose_le: "2026-07-01" } })
    assert_response :success
    assert_equal "filed", r.dig("exercice", "approbation", "etape")
    assert y2025.reload.discharge_granted?

    r = geste(:patch, "approbation", { approbation: { depose_le: "2026-07-02" } })
    assert_response :success
    fy = y2025.reload
    assert_equal [ ag.id, true, Date.new(2026, 7, 2) ], [ fy.approved_by_assembly_id, fy.discharge_granted?, fy.filed_on ]

    r = geste(:post, "rouvrir", { motif: "Erreur" })
    assert_equal "reopen_approved", r.dig("error", "code")
  end

  test "un membre lit mais ne fait aucun geste (403)" do
    connecter(@membre)
    l = lire
    assert_not l["admin"]
    f = fiche
    assert_equal({ "cloturer" => false, "rouvrir" => false, "annexe" => false, "approbation" => false }, f["gestes"])
    %w[cloturer rouvrir].each do |nom|
      r = geste(:post, nom, { motif: "x" })
      assert_response :forbidden
      assert_equal "forbidden", r.dig("error", "code")
    end
    geste(:patch, "annexe", { annexe: { informations: "x" } })
    assert_response :forbidden
    geste(:patch, "approbation", { approbation: { assemblee_id: "" } })
    assert_response :forbidden
    assert y2025.reload.open?
  end

  test "isolation : exercice, structure ou AG d'un autre hub" do
    autre = hubs(:catalunya)
    structure = autre.structures.first || autre.structures.create!(name: "Structure Exemple")
    etranger = autre.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    connecter
    get "/api/v1/my/administratif/exercices/#{etranger.id}"
    assert_response :not_found
    geste(:post, "cloturer", {}, etranger)
    assert_response :not_found
    assert etranger.reload.open?

    l = lire(structure_id: structure.id)
    assert_equal @structure.id, l.dig("structure", "id")

    lire
    geste(:post, "cloturer")
    ag = autre.general_assemblies.create!(structure: structure, held_on: Date.new(2026, 6, 13))
    r = geste(:patch, "approbation", { approbation: { assemblee_id: ag.id } })
    assert_response :unprocessable_content
    assert_nil y2025.reload.approved_by_assembly_id
    assert_match "n'existe pas", r.dig("error", "messages", 0)
  end

  test "sans la lentille : 403 ; écrire exige la même origine" do
    InterfaceGrant.where(user: @membre).delete_all
    connecter(@membre)
    get "/api/v1/my/administratif/exercices"
    assert_response :forbidden
    sign_out rescue nil

    connecter
    lire
    post "/api/v1/my/administratif/exercices/#{y2025.id}/cloturer", as: :json
    assert_response :forbidden
    assert y2025.reload.open?
  end
end
