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

  # La liste (exercices créés depuis la première pièce, état « à clôturer ») est prouvée par
  # `api_my_administratif_exercices_test.rb` (« la liste ... créés à la demande »).
  test "la liste v1 mène à l'écran React, structure emportée ; un autre hub reste introuvable" do
    expense!
    get administratio_fiscal_years_path(structure_id: @structure.id)
    assert_redirected_to "/app/administratif/exercices?structure_id=#{@structure.id}"
    other_hub = Hub.where.not(id: @hub.id).first
    other = other_hub.structures.first || other_hub.structures.create!(name: "Autre")
    get administratio_fiscal_years_path(structure_id: other.id)
    assert_redirected_to "/app/administratif/exercices?structure_id=#{@structure.id}", "la structure d'un autre hub n'est jamais emportée"
  end

  # La page d'un exercice est celle de l'écran React (tiroir `?fiche=`) : ce que ces tests y lisaient (contrôles,
  # bouton, chiffres, rubriques, annexe, approbation) est prouvé par `api_my_administratif_exercices_test.rb` et par
  # `Exercices.test.tsx`. Ici restent les gestes v1 (POST), qui servent encore l'API et les anciens formulaires.
  test "la clôture v1 est refusée par un contrôle bloquant" do
    expense!(status: "planned", name: "Pelle prévue")
    FiscalYear.ensure_for(@structure)

    post close_administratio_fiscal_year_path(y2025)
    assert_redirected_to administratio_fiscal_year_path(y2025)
    assert y2025.reload.open?
  end

  test "un admin clôture puis rouvre ; la pièce affiche le verrou" do
    piece = expense!
    FiscalYear.ensure_for(@structure)

    post close_administratio_fiscal_year_path(y2025)
    assert_redirected_to administratio_fiscal_year_path(y2025)
    assert y2025.reload.closed?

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
    FiscalYear.ensure_for(@structure)
    post close_administratio_fiscal_year_path(y2025)
    assert y2025.reload.open?
  end

  test "un exercice d'un autre hub reste introuvable" do
    other_hub = Hub.where.not(id: @hub.id).first
    other = other_hub.fiscal_years.create!(structure: Structure.default_for(other_hub) || other_hub.structures.create!(name: "X"),
                                           starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    get administratio_fiscal_year_path(other)
    assert_response :not_found
    get annexe_administratio_fiscal_year_path(other)
    assert_response :not_found
  end

  test "la page d'un exercice et son annexe mènent à l'écran React, structure de l'exercice emportée" do
    expense!
    FiscalYear.ensure_for(@structure)
    get administratio_fiscal_year_path(y2025)
    assert_redirected_to "/app/administratif/exercices?fiche=#{y2025.id}&structure_id=#{@structure.id}"
    get annexe_administratio_fiscal_year_path(y2025)
    assert_redirected_to "/app/administratif/exercices?fiche=#{y2025.id}&mode=annexe&structure_id=#{@structure.id}"
  end

  # ── Priorité 3 — comptes annuels ─────────────────────────────────────

  test "le PDF des comptes annuels se télécharge" do
    expense!(expense_type: "merchandise")
    FiscalYear.ensure_for(@structure)

    get comptes_administratio_fiscal_year_path(y2025)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF")
    assert_match "comptes-annuels-", response.headers["Content-Disposition"]
  end

  test "l'annexe v1 enregistrée en euros revient à l'écran React" do
    expense!
    FiscalYear.ensure_for(@structure)

    patch annexe_administratio_fiscal_year_path(y2025),
          params: { annex: { patrimoine: { stocks: "1 500,00", machines: "" }, droits_engagements: "Subside promis : 5 000 €" } }
    assert_redirected_to administratio_fiscal_year_path(y2025, anchor: "comptes-annuels")
    assert_equal 150_000, y2025.annex.dig("patrimoine", "stocks")
    assert_equal "Subside promis : 5 000 €", y2025.legal["droits_engagements"]
  end

  test "un membre non admin ne peut pas enregistrer l'annexe" do
    expense!
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    FiscalYear.ensure_for(@structure)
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
    FiscalYear.ensure_for(@structure)
    y2025.close!(by: @user)
    assembly = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13), title: "AG ordinaire 2026")

    patch approbation_administratio_fiscal_year_path(y2025),
          params: { approval: { approved_by_assembly_id: assembly.id, discharge_granted: "1", filed_on: "" } }
    assert_redirected_to administratio_fiscal_year_path(y2025, anchor: "approbation")
    assert_equal [ assembly.id, true ], [ y2025.approved_by_assembly_id, y2025.discharge_granted ]

    get "/api/v1/my/administratif/gouvernance", params: { structure_id: @structure.id }
    assert_response :success
    comptes = response.parsed_body.dig("administratif_gouvernance", "comptes")
    assert comptes.any? { |c| c["etape"] == "to_file" && c["titre"].include?("2025") }, "la gouvernance suit l'approbation : à déposer"

    patch approbation_administratio_fiscal_year_path(y2025), params: { approval: { approved_by_assembly_id: assembly.id, discharge_granted: "1", filed_on: "2026-05-01" } }
    assert_redirected_to administratio_fiscal_year_path(y2025, anchor: "approbation")
    assert_match "précéder", flash[:alert].to_s
    assert_nil y2025.filed_on
  end
end
