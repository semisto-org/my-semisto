require "test_helper"

# Audit comptable 2026-10-20 (priorité 2) — l'écran « Exercices » : liste, bilan,
# contrôles avant clôture, clôture et réouverture (admins), verrou affiché sur
# la pièce.
class AdministratioFiscalYearsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
  end

  def expense!(**attrs)
    @hub.expenses.create!({ name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                            status: "processing", invoice_date: Date.new(2025, 3, 2) }.merge(attrs))
  end

  def y2025 = FiscalYear.find_by!(structure: @structure, starts_on: Date.new(2025, 1, 1))

  test "la liste crée les exercices depuis la première pièce et donne leur état" do
    expense!
    get administratio_fiscal_years_path
    assert_response :success
    labels = css_select("[data-testid=fiscal-year-row]").map(&:text)
    assert(labels.any? { |t| t.include?("Exercice 2025") })
    assert(labels.any? { |t| t.include?("Exercice #{Date.current.year}") })
    assert_select "[data-testid=fiscal-year-status][data-state=to_close]"
  end

  test "le bilan montre les contrôles bloquants et refuse la clôture" do
    expense!(status: "planned", name: "Pelle prévue")
    get administratio_fiscal_years_path
    get administratio_fiscal_year_path(y2025)
    assert_response :success
    assert_select "[data-testid=fiscal-year-check][data-check=planned_expenses][data-level=blocking]", text: /Pelle prévue/
    assert_select "[data-testid=fiscal-year-close-button][disabled]"

    post close_administratio_fiscal_year_path(y2025)
    assert_redirected_to administratio_fiscal_year_path(y2025)
    assert y2025.reload.open?
  end

  test "un admin clôture puis rouvre ; la pièce affiche le verrou" do
    piece = expense!
    get administratio_fiscal_years_path
    get administratio_fiscal_year_path(y2025)
    assert_select "[data-testid=fiscal-year-check][data-check=missing_documents_expenses][data-level=warning]"
    assert_select "[data-testid=fiscal-year-close-button]:not([disabled])"

    post close_administratio_fiscal_year_path(y2025)
    assert_redirected_to administratio_fiscal_year_path(y2025)
    assert y2025.reload.closed?
    follow_redirect!
    assert_select "[data-testid=fiscal-year-closed]"
    assert_select "[data-testid=fiscal-year-kpi-expenses]", text: /100,00/

    get administratio_expense_path(piece), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=piece-deletion-locked][data-reason=fiscal-year]"

    delete administratio_expense_path(piece), params: { deletion_reason: "doublon" }
    assert Expense.exists?(piece.id), "une pièce d'un exercice clôturé ne se supprime pas"

    patch administratio_expense_path(piece), params: { expense: { name: "Autre nom" } }
    assert_equal "Terreau", piece.reload.name

    post reopen_administratio_fiscal_year_path(y2025), params: { reason: "" }
    assert y2025.reload.closed?, "pas de réouverture sans motif"
    post reopen_administratio_fiscal_year_path(y2025), params: { reason: "Facture oubliée" }
    assert y2025.reload.open?
  end

  test "seul un admin du hub clôture" do
    expense!
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get administratio_fiscal_years_path
    get administratio_fiscal_year_path(y2025)
    assert_select "[data-testid=fiscal-year-close]", count: 0
    post close_administratio_fiscal_year_path(y2025)
    assert y2025.reload.open?
  end

  test "un exercice d'un autre hub reste introuvable" do
    other_hub = Hub.where.not(id: @hub.id).first
    other = other_hub.fiscal_years.create!(structure: Structure.default_for(other_hub) || other_hub.structures.create!(name: "X"),
                                           starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    get administratio_fiscal_year_path(other)
    assert_response :not_found
  end

  # ── Priorité 3 — comptes annuels ─────────────────────────────────────

  test "le bilan montre les comptes annuels au modèle légal et le PDF se télécharge" do
    expense!(expense_type: "merchandise")
    @hub.revenues.create!(name: "Cotisations 2025", category: "Cotisations", amount_excl_vat_cents: 30_000, vat_rate: "0",
                          status: "received", date: Date.new(2025, 2, 1), received_at: Date.new(2025, 2, 1))
    get administratio_fiscal_years_path
    get administratio_fiscal_year_path(y2025)
    assert_response :success
    assert_select "[data-testid=fiscal-year-legal-expenses] [data-rubric=marchandises]", text: /100,00/
    assert_select "[data-testid=fiscal-year-legal-revenues] [data-rubric=cotisations]", text: /300,00/
    assert_select "[data-testid=fiscal-year-accounts-pdf]", text: /projet de comptes/
    assert_select "[data-testid=fiscal-year-edit-annex]"

    get comptes_administratio_fiscal_year_path(y2025)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF")
    assert_match "comptes-annuels-", response.headers["Content-Disposition"]
  end

  test "l'annexe se complète en euros, va au journal et nourrit l'état du patrimoine" do
    expense!
    get administratio_fiscal_years_path
    get annexe_administratio_fiscal_year_path(y2025)
    assert_response :success
    assert_select "[data-testid=annex-computed-dettes_fournisseurs]", text: /121,00/
    assert_select "input[data-testid=annex-liquidites]", count: 0

    patch annexe_administratio_fiscal_year_path(y2025),
          params: { annex: { patrimoine: { stocks: "1 500,00", machines: "" }, droits_engagements: "Subside promis : 5 000 €" } }
    assert_redirected_to administratio_fiscal_year_path(y2025, anchor: "comptes-annuels")
    assert_equal 150_000, y2025.annex.dig("patrimoine", "stocks")
    assert_equal "Subside promis : 5 000 €", y2025.legal["droits_engagements"]
    follow_redirect!
    assert_select "[data-testid=fiscal-year-patrimoine]", text: /Stocks/
  end

  test "un membre non admin voit l'annexe sans pouvoir l'enregistrer" do
    expense!
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get administratio_fiscal_years_path
    patch annexe_administratio_fiscal_year_path(y2025), params: { annex: { informations: "x" } }
    assert_redirected_to administratio_fiscal_year_path(y2025)
    assert_equal({}, y2025.annex)
  end

  test "la recette choisit sa rubrique des comptes annuels" do
    get new_administratio_revenue_path
    assert_select "select[data-testid=revenue-legal-rubric] option[value=subsides]"
    post administratio_revenues_path, params: { revenue: { name: "Don Fondation", category: "Formations", legal_rubric: "dons_legs",
                                                           amount_excl_vat_euros: "100", vat_rate: "0", status: "received",
                                                           date: Date.current, structure_id: @structure.id } }
    assert_equal "dons_legs", @hub.revenues.find_by!(name: "Don Fondation").legal_rubric
  end

  # ── Priorité 4 — approbation des comptes ─────────────────────────────

  test "un exercice clôturé s'approuve en AG, puis se dépose ; la gouvernance le suit" do
    expense!
    get administratio_fiscal_years_path
    y2025.close!(by: @user)
    assembly = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13), title: "AG ordinaire 2026")

    get administratio_fiscal_year_path(y2025)
    assert_select "[data-testid=fiscal-year-approval][data-stage=to_approve]"
    assert_select "select[data-testid=approval-assembly] option", text: "AG ordinaire 2026"

    patch approbation_administratio_fiscal_year_path(y2025),
          params: { approval: { approved_by_assembly_id: assembly.id, discharge_granted: "1", filed_on: "" } }
    assert_redirected_to administratio_fiscal_year_path(y2025, anchor: "approbation")
    assert_equal [ assembly.id, true ], [ y2025.approved_by_assembly_id, y2025.discharge_granted ]

    get "/api/v1/my/administratif/gouvernance", params: { structure_id: @structure.id }
    assert_response :success
    comptes = response.parsed_body.dig("administratif_gouvernance", "comptes")
    assert comptes.any? { |c| c["etape"] == "to_file" && c["titre"].include?("2025") }, "la gouvernance suit l'approbation : à déposer"

    patch approbation_administratio_fiscal_year_path(y2025), params: { approval: { approved_by_assembly_id: assembly.id, discharge_granted: "1", filed_on: "2026-05-01" } }
    follow_redirect!
    assert_match "précéder", flash[:alert].to_s
    assert_nil y2025.filed_on
  end
end
