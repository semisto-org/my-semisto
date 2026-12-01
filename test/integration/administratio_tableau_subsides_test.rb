require "test_helper"

# 2026-11-01 (Michael) — les subsides « façon Airtable » : colonnes retenues par
# personne, totaux en pied ; le subside s'ouvre et se modifie dans le panneau,
# titre / statut / montant / dates se corrigent en ligne.
class AdministratioTableauSubsidesTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
  end

  def subside(titre = "Haies 2026", granted: 5_000_00, status: "granted")
    @hub.subsidies.create!(structure: @structure, title: titre, funder_name: "SPW", status: status, granted_cents: granted)
  end

  test "colonnes, totaux en pied et colonnes retenues" do
    subside
    subside("Vergers", granted: 2_000_00, status: "requested")
    get administratio_subsidies_path
    assert_select "[data-testid=subsidy-row]", 2
    assert_select "[data-testid=subsidies-footer-granted]", text: "7 000,00 €"
    assert_select "[data-testid=subsidies-footer-to_receive]", text: "5 000,00 €"
    assert_select "[data-testid=subsidies-kpi-granted]", text: /5 000,00/

    patch administratio_table_columns_path("subsidies"), params: { order: %w[granted title], hidden: %w[title funder] }, as: :json
    assert_response :no_content
    assert_equal %w[funder], @user.reload.view_preference("administratio:columns:subsidies")["hidden"]
  end

  test "le subside s'ouvre et se modifie dans le panneau" do
    s = subside
    get administratio_subsidy_path(s), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=subsidy-drawer] [data-testid=subsidy-kpis]"
    get edit_administratio_subsidy_path(s), headers: FRAME
    assert_select "[data-testid=subsidy-edit-drawer] [data-testid=subsidy-form]"
    patch administratio_subsidy_path(s), params: { subsidy: { title: "Haies et mares", granted: "6 000" } }, headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal 6_000_00, s.reload.granted_cents
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(s, :rangee)}"), response.body
    assert_match "subsidy-drawer-saved", response.body
    patch administratio_subsidy_path(s), params: { subsidy: { title: "" } }, headers: FRAME
    assert_response :unprocessable_content
    assert_select "[data-testid=subsidy-edit-drawer] [data-testid=form-errors]"
  end

  test "en ligne : titre, statut, montant et dates, avec leurs refus" do
    s = subside
    patch champ_administratio_subsidy_path(s), params: { field: "title", value: " Haies " }, headers: STREAM
    assert_response :success
    assert_equal "Haies", s.reload.title
    patch champ_administratio_subsidy_path(s), params: { field: "status", value: "closed" }, headers: STREAM
    assert_equal "closed", s.reload.status
    patch champ_administratio_subsidy_path(s), params: { field: "granted", value: "7 500,50 €" }, headers: STREAM
    assert_equal 7_500_50, s.reload.granted_cents
    patch champ_administratio_subsidy_path(s), params: { field: "report_due_on", value: "2027-03-31" }, headers: STREAM
    assert_equal Date.new(2027, 3, 31), s.reload.report_due_on
    patch champ_administratio_subsidy_path(s), params: { field: "granted", value: "-5" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Accordé/
    patch champ_administratio_subsidy_path(s), params: { field: "status", value: "perdu" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_subsidy_path(s), params: { field: "decided_on", value: "hier" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_subsidy_path(s), params: { field: "hub_id", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal 7_500_50, s.reload.granted_cents
  end
end
