require "application_system_test_case"

# Issue #372 : notes de frais kilométriques. Rendu réel de l'écran React
# (`/app/administration/mileage`) + capture PR. Le calcul, les gestes d'admin, la
# correction, la suppression, le journal et la reprise Notion sont prouvés par
# `FraisKm.test.tsx` et `api_my_administratif_frais_km_test.rb` (les anciennes
# pages v1 y mènent : `redirections_react_test.rb`).
class AdministratioMileageClaimsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one) # admin du hub
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)

    @hub.mileage_claims.create!(user: users(:two), kilometers: 340, period: "01-03/2026",
                                journey: "Yvoir → Namur, chantier jardin-forêt")
    paid = @hub.mileage_claims.create!(user: @user, kilometers: 120, period: "10-12/2025",
                                       journey: "Yvoir → Bruxelles, AG")
    paid.approve!(by: @user)
    paid.mark_paid!(on: Date.current - 10)
    @hub.mileage_claims.create!(user: users(:two), kilometers: 55, period: "04-06/2026")
                       .reject!(by: @user, reason: "Trajet déjà remboursé en avril")
  end

  test "la liste rend les statuts, le total et les onglets" do
    sign_in_as @user
    visit "/app/administration/mileage?fiscal_year=tous"

    assert_selector "table tbody tr", count: 3
    assert_text "À valider"
    assert_text "Payée"
    assert_text "Refusée"
    screenshot_responsive("administratio-frais-km-liste")
  end

  # #749 — la saisie manuelle a DISPARU : les notes naissent du job mensuel, à
  # partir des kilomètres des feuilles de temps. L'écran doit le DIRE, sinon on
  # cherche un bouton « Nouvelle note » qui n'existe plus.
  test "la liste annonce la génération automatique et n'offre plus de saisie manuelle" do
    sign_in_as @user
    visit "/app/administration/mileage?fiscal_year=tous"

    assert_text I18n.t("administratio.mileage_claims.auto_notice")
    assert_no_text "Nouvelle note"
  end

  test "la note s'ouvre dans le tiroir : le calcul, et l'ancienne page y mène" do
    claim = @hub.mileage_claims.find_by(period: "01-03/2026")
    sign_in_as @user
    visit administratio_mileage_claim_path(claim)

    assert_current_path(/\/app\/administration\/mileage\?record=#{claim.id}/)
    assert_text claim.reference
    assert_text "340 km"
    screenshot_responsive("administratio-frais-km-detail")
  end
end
