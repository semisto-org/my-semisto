require "application_system_test_case"

# #405 — structures phase 2 : les sélecteurs de structure des écrans Administratio
# (Échéancier, Vue d'ensemble ; la Caisse est en React). L'écran Membres est en React : son filtre par structure se prouve dans
# `api_my_administration_members_test.rb` et `Membres.test.tsx`. La liste des AG et leur formulaire sont en React : le filtre par
# structure se prouve dans `api_my_administration_governance_test.rb`, la création dans une structure
# choisie (et le refus d'une structure d'un autre hub) dans `administratio_structures_phase2_test.rb`
# (intégration) et `api_parity_administratio_test.rb`.
class AdministratioStructuresPhase2Test < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @default = @hub.structures.find_by(default: true) || @hub.structures.create!(name: "ASBL principale", default: true)
    @second = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise", position: 1)
  end

  # La caisse est en React ; le sélecteur de la barre se prouve sur l'Échéancier, qui regarde UNE structure comme elle.
  # Le solde de chaque caisse l'est par `api_my_administration_cash_register_test.rb`.
  test "la structure se choisit en tête de la barre et l'écran la suit" do
    sign_in_as @user
    visit administratio_deadlines_path(ancienne: 1)
    assert_selector "details[data-testid=administratio-structure]"
    choose_structure "Yggdrasil ASBL"
    assert_selector "[data-testid=administratio-structure-nom]", text: "Yggdrasil ASBL"
    assert_match "structure_id=#{@second.id}", page.current_url
    screenshot_responsive("administratio-echeancier-par-structure")
  end

  private

  # Administratif façon Stripe — la structure se choisit en tête de la barre.
  def choose_structure(name)
    find("details[data-testid=administratio-structure] summary").click
    find("[data-testid=administratio-structure-choix]", text: name).click
    assert_selector "[data-testid=administratio-structure-nom]", text: name
  end
end
