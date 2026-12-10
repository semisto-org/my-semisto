require "application_system_test_case"

# #405 — structures phase 2 : les sélecteurs de structure des écrans Administratio
# (Membres, Caisse, Vue d'ensemble). La liste des AG et leur formulaire sont en React : le filtre par
# structure se prouve dans `api_my_administratif_gouvernance_test.rb`, la création dans une structure
# choisie (et le refus d'une structure d'un autre hub) dans `administratio_structures_phase2_test.rb`
# (intégration) et `api_parite_administratio_test.rb`.
class AdministratioStructuresPhase2Test < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @default = @hub.structures.find_by(default: true) || @hub.structures.create!(name: "ASBL principale", default: true)
    @second = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise", position: 1)
  end

  test "la caisse affichée suit la structure choisie" do
    CashAccount.caisse_for(@hub, structure: @second)
      .transactions.create!(date: Date.current, amount_cents: 4_200, source: "manual", currency: "EUR")

    sign_in_as @user
    visit administratio_caisse_path
    assert_selector "details[data-testid=administratio-structure]"
    choisir_structure "Yggdrasil ASBL"
    assert_text "42,00"
    screenshot_responsive("administratio-caisse-par-structure")
  end

  test "l'écran Membres filtre par structure" do
    enrollment = @hub.member_enrollments.first
    skip "pas d'adhésion dans ce hub de test" if enrollment.nil?
    enrollment.update!(structure: @second)

    sign_in_as @user
    visit administratio_members_path
    assert_selector "details[data-testid=administratio-structure]"
    choisir_structure "Yggdrasil ASBL"
    assert_text enrollment.member.name
    screenshot_responsive("administratio-membres-filtre-structure")
  end

  private

  # Administratif façon Stripe — la structure se choisit en tête de la barre.
  def choisir_structure(nom)
    find("details[data-testid=administratio-structure] summary").click
    find("[data-testid=administratio-structure-choix]", text: nom).click
    assert_selector "[data-testid=administratio-structure-nom]", text: nom
  end
end
