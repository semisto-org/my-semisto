require "test_helper"

# 2026-10-28 (Michael) : « Jardins d'ici » et « Beauvechain » sont des projets
# internes, sans client facturé : le Reporting Design Labs les montre dans une
# section à part, hors des chiffres clients, du graphique et de la liste des
# projets sans recette. Le marqueur (`design_kind` « interne ») se pose sur le
# Reporting du projet.
class DesignLabInternalProjectsTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def project!(name, design_kind: nil, phase: "implementation", invoiced_cents: 0, hours: 0)
    project = Project.create!(hub: @hub, name: name, kind: "design", creator: users(:one), access: "all_access",
                              pole: @world[:design], design_phase: phase, design_kind: design_kind)
    if invoiced_cents.positive?
      @hub.revenues.create!(name: "Facture #{name}", amount_excl_vat_cents: invoiced_cents, vat_rate: "0", status: "received",
                            payment_method: "bank_transfer", date: Date.current - 30, project: project, pole: @world[:design],
                            category: "Design", structure: @world[:structure])
    end
    financio_timesheet!(project, user: users(:one), hours: hours, on: Date.current - 10) if hours.positive?
    project
  end

  test "un projet interne sort des listes clients et a sa propre section" do
    project!("Jardins d'ici", design_kind: "interne", hours: 12)
    project!("Beauvechain", design_kind: "interne", phase: "completed", invoiced_cents: 50_000, hours: 4)

    portfolio = Financio::DesignPortfolio.new(Financio::Scope.new(hub: @hub, structure: @world[:structure]))
    assert_equal [ "Beauvechain", "Jardins d'ici" ], portfolio.internal_rows.map { _1.project.name }.sort
    names = (portfolio.with_revenue_rows + portfolio.without_revenue_rows + portfolio.net_rows).map { _1.project.name }
    assert_not_includes names, "Jardins d'ici"
    assert_not_includes names, "Beauvechain"

    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-internal]" do
      assert_select "[data-testid=financio-dl-internal-row]", count: 2
      assert_select "[data-testid=financio-dl-internal-total]", text: /2 projets · 16/
    end
    assert_select "[data-testid=financio-dl-row]", text: /Jardins d'ici|Beauvechain/, count: 0
    assert_select "[data-testid=financio-dl-other-row]", text: /Jardins d'ici|Beauvechain/, count: 0
    assert_select "[data-testid=financio-dl-net-row]", text: /Beauvechain/, count: 0
  end

  test "sans projet interne, pas de section" do
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-internal]", count: 0
  end

  test "le Reporting du projet pose et retire le marqueur" do
    Membership.find_or_create_by!(user: users(:one), hub: @hub).update!(role: "admin")
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    project = project!("Jardins d'ici", hours: 3)

    get project_reporting_path(project, ancienne: 1)
    assert_select "[data-testid=reporting-design-internal-toggle]:not([checked])"

    patch project_design_path(project, return_to: "reporting"), params: { project: { design_kind: "interne" } }
    assert_redirected_to project_reporting_path(project)
    assert project.reload.design_internal?
    get project_reporting_path(project, ancienne: 1)
    assert_select "[data-testid=reporting-design-internal-toggle][checked]"

    patch project_design_path(project, return_to: "reporting"), params: { project: { design_kind: "client" } }
    assert_not project.reload.design_internal?
  end
end
