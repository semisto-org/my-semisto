require "test_helper"

# 2026-11-01 (Michael) — les notes de frais kilométriques « façon Airtable » :
# colonnes retenues par personne, totaux en pied, la note s'ouvre et se corrige
# dans le panneau latéral, période / trajet / kilomètres se corrigent en ligne.
class AdministratioTableauFraisKmTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two)
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @member, interface: "administratio", hub: @hub)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def note(user = @member, km: 100, **attrs)
    @hub.mileage_claims.create!(user: user, kilometers: km, period: "01-03/2026", **attrs)
  end

  test "colonnes, totaux en pied et colonnes retenues pour la personne" do
    note(km: 100)
    note(km: 50.5)
    enter(@admin)
    get administratio_mileage_claims_path
    assert_select "[data-testid=mileage-claims-table] thead th[data-col]", Administratio::TableColumns::TABLES["mileage_claims"][:columns].size
    assert_select "[data-testid=mileage_claims-footer-amount]", text: "63,21 €"
    assert_select "[data-testid=mileage_claims-footer-kilometers]", text: "150,5 km"
    assert_select "[data-testid=mileage_claims-footer-label]", text: /2 notes/

    patch administratio_table_columns_path("mileage_claims"), params: { order: %w[period reference], hidden: %w[status reference] }, as: :json
    assert_response :no_content
    assert_equal %w[status], @admin.reload.view_preference("administratio:columns:mileage_claims")["hidden"], "la référence reste affichée"
  end

  test "la ligne s'ouvre dans le panneau, et la note s'y corrige" do
    claim = note
    enter(@admin)
    get administratio_mileage_claim_path(claim), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=mileage-claim-drawer]"
    assert_select "[data-testid=mileage-claim-drawer-edit]"
    assert_select "[data-testid=edit-claim]", { count: 0 }, "dans le panneau, « Modifier » est dans l'en-tête"

    get edit_administratio_mileage_claim_path(claim), headers: FRAME
    assert_select "[data-testid=mileage-claim-edit-drawer] [data-testid=edit-claim-form]"

    patch administratio_mileage_claim_path(claim), params: { mileage_claim: { kilometers: "80", period: "04/2026" } }, headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal 80, claim.reload.kilometers
    assert_match %(turbo-stream action="replace" target="#{ActionView::RecordIdentifier.dom_id(claim, :rangee)}"), response.body
    assert_match "mileage-claim-drawer-saved", response.body

    patch administratio_mileage_claim_path(claim), params: { mileage_claim: { kilometers: "beaucoup" } }, headers: FRAME
    assert_response :unprocessable_content
    assert_select "[data-testid=mileage-claim-edit-drawer] [data-testid=mileage-claim-errors]"
  end

  test "en ligne : période, trajet et kilomètres ; le montant suit" do
    claim = note
    enter(@admin)
    patch champ_administratio_mileage_claim_path(claim), params: { field: "kilometers", value: "95,5" }, headers: STREAM
    assert_response :success
    assert_equal 95.5, claim.reload.kilometers.to_f
    assert_equal (95.5 * claim.rate_cents).round, claim.amount_cents
    patch champ_administratio_mileage_claim_path(claim), params: { field: "period", value: " 05/2026 " }, headers: STREAM
    assert_equal "05/2026", claim.reload.period
    patch champ_administratio_mileage_claim_path(claim), params: { field: "journey", value: "Yvoir, Namur" }, headers: STREAM
    assert_equal "Yvoir, Namur", claim.reload.journey
    patch champ_administratio_mileage_claim_path(claim), params: { field: "kilometers", value: "douze" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Kilomètres/
    patch champ_administratio_mileage_claim_path(claim), params: { field: "status", value: "paid" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "submitted", claim.reload.status
  end

  test "figée : note décidée pour son auteur, kilomètres d'une note liée à sa dépense" do
    claim = note
    claim.approve!(by: @admin)
    enter(@member)
    get administratio_mileage_claims_path
    assert_select "[data-testid=mileage-claim-cell-period][title]"
    patch champ_administratio_mileage_claim_path(claim), params: { field: "period", value: "x" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "01-03/2026", claim.reload.period

    claim.mark_paid!(on: Date.current)
    assert claim.reload.amount_locked?
    enter(@admin)
    patch champ_administratio_mileage_claim_path(claim), params: { field: "kilometers", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_mileage_claim_path(claim), params: { field: "journey", value: "Corrigé" }, headers: STREAM
    assert_response :success
    assert_equal "Corrigé", claim.reload.journey
  end
end
