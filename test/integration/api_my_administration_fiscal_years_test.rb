require "test_helper"

# v2 (A21) : les exercices d'une structure (`/api/v1/my/administration/fiscal-years`),
# pour l'écran React `/app/administration/fiscal-years`. Mêmes chiffres, mêmes
# contrôles et mêmes gestes que l'écran v1 (`administratio/fiscal_years`) ;
# la garde est la lentille administratio du hub, les gestes sont réservés aux
# admins du hub ; un exercice d'un autre hub n'existe pas.
class ApiMyAdministrationFiscalYearsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre de wallonie
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @member, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    Current.user = @admin
    @compost = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21", structure: @structure,
                                     status: "processing", invoice_date: Date.new(2025, 3, 2))
    Current.reset
  end

  def sign_in(user = @admin)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def read(params = {})
    get "/api/v1/my/administration/fiscal-years", params: params
    assert_response :success
    JSON.parse(response.body)["administration_fiscal_years"]
  end

  def y2025 = FiscalYear.find_by!(structure: @structure, starts_on: Date.new(2025, 1, 1))

  def record_sheet(fy = y2025)
    get "/api/v1/my/administration/fiscal-years/#{fy.id}"
    assert_response :success
    JSON.parse(response.body)["fiscal_year"]
  end

  def gesture(verb, name, params = {}, fy = y2025)
    send(verb, "/api/v1/my/administration/fiscal-years/#{fy.id}/#{name}", params: params, as: :json, headers: ORIGIN)
    JSON.parse(response.body)
  end

  test "la liste : les exercices de la structure, créés à la demande, chiffrés, avec la coquille" do
    sign_in
    l = read(structure_id: @structure.id)
    assert l["bar"] && l["context"]
    assert_equal @structure.id, l.dig("structure", "id")
    assert l["admin"]
    # Le sous-titre et la note de la liste v1 : les comptes de la structure, et la règle des exercices civils.
    assert_equal "Les comptes de #{@structure.name}, exercice par exercice : on contrôle, puis on clôture.", l["subtitle"]
    assert_equal I18n.t("administratio.fiscal_years.index_hint"), l["help"]
    row = l["fiscal_years"].find { |e| e["year"] == 2025 }
    assert_equal [ "Exercice 2025", "to_close", 10_000 ], [ row["label"], row.dig("state", "key"), row["expenses_cents"] ]
    assert_equal "current", l["fiscal_years"].first.dig("state", "key")
  end

  test "la fiche : bilan, contrôles, comptes annuels, annexe, approbation, gestes de l'admin" do
    sign_in
    read
    f = record_sheet
    assert_equal 10_000, f.dig("figures", "expenses_cents")
    assert_equal [ "missing_documents_expenses" ], f["checks"].map { |c| c["key"] }
    check = f["checks"].first
    assert_not check["blocking"]
    assert_equal "Terreau", check.dig("elements", 0, "label")
    assert_equal "/app/administration/expenses?fiscal_year=2025&record=#{@compost.id}&structure_id=#{@structure.id}", check.dig("elements", 0, "url")
    assert f["cloturable"]
    assert_equal 12_100, f.dig("debts", "total_cents")
    assert_equal "/administratio/fiscal-years/#{y2025.id}/accounts", f.dig("annual_accounts", "pdf", "url")
    assert_equal "Dépenses", f.dig("annual_accounts", "states", 0, "label")
    # Les dettes fournisseurs (121,00) et les liquidités sont calculées, jamais saisies ; l'état au modèle légal
    # range la dépense dans sa rubrique.
    line_items = f.dig("annex", "patrimoine").flat_map { |c| c["line_items"] }.index_by { |p| p["key"] }
    assert_equal [ true, 12_100 ], [ line_items["dettes_fournisseurs"]["computed"], line_items["dettes_fournisseurs"]["cents"] ]
    assert line_items["liquidites"]["computed"]
    assert_equal "to_close", f.dig("approval", "step")
    assert_equal({ "close" => true, "reopen" => false, "annex" => true, "approval" => false }, f["gestures"])
    assert_includes f.dig("confirmations", "close"), "Clôturer l'exercice 2025"
    assert_not_includes response.body, "—"
  end

  test "les comptes annuels au modèle légal rangent dépenses et recettes par rubrique, le PDF est un projet tant que l'exercice est ouvert" do
    Current.user = @admin
    @hub.expenses.create!(name: "Marchandises", amount_excl_vat_euros: "100", vat_rate: "21", structure: @structure,
                          expense_type: "merchandise", status: "processing", invoice_date: Date.new(2025, 4, 2))
    @hub.revenues.create!(name: "Cotisations 2025", category: "Cotisations", amount_excl_vat_cents: 30_000, vat_rate: "0", structure: @structure,
                          status: "received", date: Date.new(2025, 2, 1), received_at: Date.new(2025, 2, 1))
    Current.reset
    sign_in
    read
    states = record_sheet.dig("annual_accounts", "states").index_by { |e| e["key"] }
    row = ->(kind, section) { states[kind]["rows"].find { |l| l["label"] == I18n.t("administratio.fiscal_years.pdf.rubrics.#{section}") } }
    assert_equal 10_000, row.call("expenses", "marchandises")["cents"]
    assert_equal 30_000, row.call("revenues", "cotisations")["cents"]
    assert_equal I18n.t("administratio.fiscal_years.download_draft"), record_sheet.dig("annual_accounts", "pdf", "label")
    assert record_sheet["gestures"]["annex"]
  end

  test "clôturer, puis rouvrir avec un motif ; la pièce de l'exercice clôturé est figée" do
    sign_in
    read
    r = gesture(:post, "close")
    assert_response :success
    assert_equal "closed", r.dig("fiscal_year", "state", "key")
    assert_match "clôturé", r["message"]
    assert r.dig("fiscal_year", "closing", "seal")
    assert_equal 10_000, r.dig("fiscal_year", "figures", "expenses_cents")
    assert_nil r.dig("fiscal_year", "checks")
    assert_equal({ "close" => false, "reopen" => true, "annex" => false, "approval" => true }, r.dig("fiscal_year", "gestures"))
    assert_raises(ActiveRecord::RecordInvalid) { @compost.reload.update!(name: "Autre") }

    r = gesture(:post, "close")
    assert_equal "already_closed", r.dig("error", "code")

    r = gesture(:post, "reopen", { reason: " " })
    assert_response :unprocessable_content
    assert_equal "reopen_reason_required", r.dig("error", "code")
    assert y2025.reload.closed?

    r = gesture(:post, "reopen", { reason: "Facture oubliée" })
    assert_response :success
    assert y2025.reload.open?
    assert_equal %w[closed reopened], r.dig("fiscal_year", "journal").map { |e| e["action"] }
    assert_equal "Facture oubliée", r.dig("fiscal_year", "journal", 1, "reason")
  end

  test "un contrôle bloquant empêche la clôture" do
    Current.user = @admin
    @hub.expenses.create!(name: "Prévue", amount_excl_vat_euros: "10", vat_rate: "21", status: "planned", invoice_date: Date.new(2025, 5, 1), structure: @structure)
    Current.reset
    sign_in
    read
    f = record_sheet
    assert_not f["cloturable"]
    assert f["checks"].find { |c| c["key"] == "planned_expenses" }["blocking"]
    r = gesture(:post, "close")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_not_closable", r.dig("error", "code")
    assert y2025.reload.open?
  end

  test "l'annexe : saisie en euros tant qu'il est ouvert, figée une fois clôturé" do
    sign_in
    read
    r = gesture(:patch, "annex", { annex: { informations: "Un bail de dix ans.", patrimoine: { machines: "1.234,50" } } })
    assert_response :success
    assert_equal "Annexe enregistrée.", r["message"]
    line_item = r.dig("fiscal_year", "annex", "patrimoine", 0, "line_items").find { |p| p["key"] == "machines" }
    assert_equal 123_450, line_item["cents"]
    assert_equal 123_450, y2025.reload.annex_assets["machines"]
    avoirs = record_sheet.dig("annual_accounts", "patrimoine").find { |c| c["key"] == "avoirs" }
    machines = avoirs["rows"].find { |l| l["label"] == I18n.t("administratio.fiscal_years.pdf.patrimoine_items.machines") }
    assert_equal 123_450, machines["cents"]

    %w[1.234 12,345 abc].each do |unreadable|
      r = gesture(:patch, "annex", { annex: { patrimoine: { machines: unreadable } } })
      assert_response :unprocessable_content
      assert_equal [ "invalid_amount", [ "machines" ] ], [ r.dig("error", "code"), r.dig("error", "fields") ]
    end
    assert_equal 123_450, y2025.reload.annex_assets["machines"]
    gesture(:patch, "annex", { annex: { patrimoine: { machines: "1.234.567" } } })
    assert_equal 123_456_700, y2025.reload.annex_assets["machines"]

    gesture(:post, "close")
    r = gesture(:patch, "annex", { annex: { informations: "Autre" } })
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed_annex", r.dig("error", "code")
  end

  test "l'approbation : seulement clôturé, par une AG de la structure tenue après la fin" do
    sign_in
    read
    ag = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13), title: "AG ordinaire 2026")
    r = gesture(:patch, "approval", { approval: { assembly_id: ag.id } })
    assert_equal "fiscal_year_approve_open", r.dig("error", "code")

    gesture(:post, "close")
    f = record_sheet
    assert_equal "to_approve", f.dig("approval", "step")
    assert_equal [ { "key" => ag.id.to_s, "label" => "AG ordinaire 2026" } ], f.dig("approval", "assemblies")

    r = gesture(:patch, "approval", { approval: { assembly_id: ag.id, waiver_granted: "1", submitted_on: "2026-06-01" } })
    assert_response :unprocessable_content
    assert_equal "invalid", r.dig("error", "code")

    r = gesture(:patch, "approval", { approval: { assembly_id: ag.id, waiver_granted: "1", submitted_on: "2026-07-01" } })
    assert_response :success
    assert_equal "filed", r.dig("fiscal_year", "approval", "step")
    assert y2025.reload.discharge_granted?

    r = gesture(:patch, "approval", { approval: { submitted_on: "2026-07-02" } })
    assert_response :success
    fy = y2025.reload
    assert_equal [ ag.id, true, Date.new(2026, 7, 2) ], [ fy.approved_by_assembly_id, fy.discharge_granted?, fy.filed_on ]

    r = gesture(:post, "reopen", { reason: "Erreur" })
    assert_equal "reopen_approved", r.dig("error", "code")
  end

  test "un membre lit mais ne fait aucun geste (403)" do
    sign_in(@member)
    l = read
    assert_not l["admin"]
    f = record_sheet
    assert_equal({ "close" => false, "reopen" => false, "annex" => false, "approval" => false }, f["gestures"])
    %w[close reopen].each do |name|
      r = gesture(:post, name, { reason: "x" })
      assert_response :forbidden
      assert_equal "forbidden", r.dig("error", "code")
    end
    gesture(:patch, "annex", { annex: { informations: "x" } })
    assert_response :forbidden
    gesture(:patch, "approval", { approval: { assembly_id: "" } })
    assert_response :forbidden
    assert y2025.reload.open?
  end

  test "isolation : exercice, structure ou AG d'un autre hub" do
    other = hubs(:catalunya)
    structure = other.structures.first || other.structures.create!(name: "Structure Exemple")
    foreign = other.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    sign_in
    get "/api/v1/my/administration/fiscal-years/#{foreign.id}"
    assert_response :not_found
    gesture(:post, "close", {}, foreign)
    assert_response :not_found
    assert foreign.reload.open?

    l = read(structure_id: structure.id)
    assert_equal @structure.id, l.dig("structure", "id")

    read
    gesture(:post, "close")
    ag = other.general_assemblies.create!(structure: structure, held_on: Date.new(2026, 6, 13))
    r = gesture(:patch, "approval", { approval: { assembly_id: ag.id } })
    assert_response :unprocessable_content
    assert_nil y2025.reload.approved_by_assembly_id
    assert_match "n'existe pas", r.dig("error", "messages", 0)
  end

  test "sans la lentille : 403 ; écrire exige la même origine" do
    InterfaceGrant.where(user: @member).delete_all
    sign_in(@member)
    get "/api/v1/my/administration/fiscal-years"
    assert_response :forbidden
    sign_out rescue nil

    sign_in
    read
    post "/api/v1/my/administration/fiscal-years/#{y2025.id}/close", as: :json
    assert_response :forbidden
    assert y2025.reload.open?
  end
end
