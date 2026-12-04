require "test_helper"

# 2026-10-28 (Michael) — « Design Morning » devient le « Design Labs
# Dashboard » ; ses écrans se parcourent par une barre d'onglets façon Academy
# (Demandes · Projets · Reporting · Stagiaires), et l'ex-écran Finances › Design
# Lab y devient l'onglet « Reporting ».
class DesignLabsDashboardTabsTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "les quatre onglets, dans l'ordre, sur chaque écran du tableau de bord" do
    { conceptio_requests_path => "requests", conceptio_designs_path => "projects",
      conceptio_reporting_path => "reporting", conceptio_interns_path => "interns" }.each do |path, active|
      get path
      assert_response :success, path
      keys = css_select("[data-testid=conceptio-tabs] a.tn-onglet").map { _1["data-testid"].delete_prefix("conceptio-tab-") }
      assert_equal %w[requests projects reporting interns], keys, path
      assert_select "[data-testid=conceptio-tab-#{active}][aria-current=page]", 1
      assert_select "[data-testid=conceptio-tabs] [aria-current=page]", 1
    end
  end

  test "l'onglet Reporting montre les projets du Design Lab" do
    get conceptio_reporting_path
    assert_select "h1", text: "Reporting"
    assert_select "[data-testid=financio-dl-row]", text: /Chapelle/
  end

  test "Finances n'a plus d'onglet Design Lab ; l'ancienne adresse mène au Reporting" do
    financio_grant!(@user)
    get "/api/v1/my/finances/overview", as: :json
    assert_not_includes JSON.parse(response.body).dig("finances_overview", "frame", "nav").map { _1["key"] }, "design_lab"
    get "/financio/design-lab"
    assert_redirected_to "/conceptio/reporting"
  end

  test "le Reporting reste fermé sans le droit Design Labs Dashboard" do
    InterfaceGrant.where(user: @user, interface: "conceptio").delete_all
    financio_grant!(@user)
    get conceptio_reporting_path
    assert_response :redirect
  end
end
