require "test_helper"

# 2026-10-24 (Michael) — « les devis font partie de l'autre app » : le Design
# Lab ne montre plus les cartes « Devis acceptés » / « En attente de réponse ».
# Mais un projet de design doit TOUJOURS pouvoir porter le montant de son devis,
# pour le reporting : il se saisit à la main sur le Reporting du projet.
class ReportingMontantDevisTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Flaya", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le montant se lit en euros à la française, et un vide efface" do
    @project.update!(design_quote_euros: "4 250,50")
    assert_equal 425_050, @project.design_quote_cents
    @project.update!(design_quote_euros: "")
    assert_nil @project.design_quote_cents
    assert_not @project.update(design_quote_euros: "beaucoup")
  end

  test "un montant saisi devient le budget du projet, et prime sur l'offre du Designer" do
    outil = @project.install_tool!(kind: "designer_map", creator: @user, url: "https://terranova.semisto.org/maps/14")
    outil.store_designer_card!("id" => 14, "name" => "Flaya",
                               "offer" => { "url" => "u", "versions" => 1,
                                            "accepted" => { "number" => 1, "accepted_at" => Time.current.iso8601, "total_htva" => 1000.0 } })
    assert Financio::ProjectReport.new(@project).budget.designer?

    @project.update!(design_quote_cents: 300_000)
    report = Financio::ProjectReport.new(@project)
    assert report.budget.manual?
    assert_equal 300_000, report.quote_cents
    row = Financio::DesignPortfolio.new(Financio::Scope.new(hub: @hub)).rows.find { _1.project == @project }
    assert_equal 300_000, row&.quote_cents
  end

  test "le Reporting du projet saisit le montant et y revient" do
    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=reporting-design-quote]", text: /Aucune offre acceptée/
    assert_select "[data-testid=reporting-design-quote-form]"

    patch project_design_path(@project, return_to: "reporting"), params: { project: { design_quote_euros: "6 000" } }
    assert_redirected_to project_reporting_path(@project)
    assert_equal 600_000, @project.reload.design_quote_cents

    get project_reporting_path(@project, ancienne: 1)
    assert_select "[data-testid=reporting-design-quote]", text: /6[[:space:]]000[[:space:]]€/
    assert_select "[data-testid=reporting-design-quote]", text: /saisi à la main/
  end

  test "un montant illisible rouvre le formulaire avec une explication" do
    patch project_design_path(@project, return_to: "reporting"), params: { project: { design_quote_euros: "beaucoup" } }
    assert_redirected_to project_reporting_path(@project)
    get project_reporting_path(@project, ancienne: 1)
    assert_select "details[open][data-testid=reporting-design-quote-edit]", text: /ne se lit pas/
    assert_nil @project.reload.design_quote_cents
  end

  test "le Design Lab n'a plus les cartes de devis" do
    financio_grant!(@user)
    conceptio_grant!(@user)
    get conceptio_reporting_path
    assert_response :success
    assert_select "[data-testid=financio-dl-quotes]", count: 0
    assert_select "[data-testid=financio-dl-pending]", count: 0
    assert_select "[data-testid=financio-dl-pending-quotes]", count: 0
    assert_select "[data-testid=financio-dl-received]"
    assert_select "[data-testid=financio-dl-hours]"
  end
end
