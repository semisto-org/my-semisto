require "test_helper"

# 3.4 — le Reporting DE PROJET lit les vraies écritures Administratio, comme le
# rapport financier hub (ISC-39b) avant lui. L'écran appelait encore
# `AccountingClient` — le satellite compta qui n'existera jamais (remplacé par
# la décision « Administratio absorbe la comptabilité », 2026-07-02) — et
# affichait « fournies par l'app compta » avec des zéros, alors que les
# écritures vivent dans la MÊME base. Conventions héritées du rapport hub :
# HT partout, par-projet = ExpenseAllocation (jamais le miroir déprécié).
class ProjectReportingFinancesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @other_one = Project.create!(hub: @hub, name: "Autre chantier", kind: "circle", creator: @user, access: "all_access")
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def expense(cents:, project:)
    e = @hub.expenses.create!(name: "Achat", amount_excl_vat_cents: cents, invoice_date: Date.current)
    e.allocations.create!(project: project, amount_cents: cents)
    e
  end

  test "the project reporting shows real internal expenses and revenues" do
    expense(cents: 12_000, project: @project)
    @hub.revenues.create!(name: "Vente", amount_excl_vat_cents: 45_000, date: Date.current, project: @project)
    # Le bruit des autres projets ne compte pas.
    expense(cents: 99_900, project: @other_one)
    @hub.revenues.create!(name: "Autre", amount_excl_vat_cents: 88_800, date: Date.current, project: @other_one)

    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=reporting-expenses]", text: /120,00/
    assert_select "[data-testid=reporting-revenues]", text: /450,00/
    # La mention « app compta satellite » a disparu avec le stub.
    assert_no_match(/compta satellite|app compta/i, response.body)
  end

  # Une dépense ventilée sur DEUX projets ne compte que sa part ici (la
  # convention ExpenseAllocation du rapport hub, jamais le montant entier).
  test "a multi-project expense counts only its allocated share" do
    e = @hub.expenses.create!(name: "Semences", amount_excl_vat_cents: 30_000, invoice_date: Date.current)
    e.allocations.create!(project: @project, amount_cents: 10_000)
    e.allocations.create!(project: @other_one, amount_cents: 20_000)

    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=reporting-expenses]", text: /100,00/
  end

  test "a project without entries shows zeros, not an unavailable notice" do
    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=reporting-expenses]", text: /0,00/
    assert_select "[data-testid=reporting-revenues]", text: /0,00/
  end
end
