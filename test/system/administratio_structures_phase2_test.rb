require "application_system_test_case"

# #405 — structures phase 2 : les sélecteurs de structure des écrans Administratio
# (AG, Membres, Caisse, Vue d'ensemble) et la création d'une AG dans une structure.
class AdministratioStructuresPhase2Test < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @default = @hub.structures.find_by(default: true) || @hub.structures.create!(name: "ASBL principale", default: true)
    @second = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise", position: 1)
  end

  test "le sélecteur de structure filtre la liste des AG" do
    @hub.general_assemblies.create!(held_on: Date.current + 10.days, title: "AG principale", structure: @default)
    @hub.general_assemblies.create!(held_on: Date.current + 20.days, title: "AG Yggdrasil", structure: @second)

    sign_in_as @user
    visit administratio_general_assemblies_path
    assert_selector "details[data-testid=administratio-structure]"
    assert_text "AG Yggdrasil"
    assert_selector "[data-testid=structure-badge]", text: "Yggdrasil ASBL"

    choisir_structure "Yggdrasil ASBL"
    assert_text "AG Yggdrasil"
    assert_no_text "AG principale"
    screenshot_responsive("administratio-ag-filtre-structure")
  end

  test "créer une AG dans la seconde structure depuis le formulaire" do
    sign_in_as @user
    visit new_administratio_general_assembly_path
    js_fill "general_assembly[title]", "AG extraordinaire"
    select "Yggdrasil ASBL", from: "general_assembly[structure_id]"
    js_submit "[data-testid=assembly-form] input[type=submit]"
    assert_text "AG extraordinaire"
    assert_equal @second, @hub.general_assemblies.find_by(title: "AG extraordinaire").structure
    screenshot_responsive("administratio-ag-nouvelle-structure")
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

  test "la vue d'ensemble restreint ses KPIs à la structure choisie" do
    @hub.expenses.create!(name: "Dépense Yggdrasil", amount_excl_vat_euros: "250", vat_rate: "0", status: "paid",
                          payment_type: "bank_transfer", invoice_date: Date.current, expense_type: "merchandise",
                          structure: @second)
    sign_in_as @user
    visit administratio_overview_path
    choisir_structure "Yggdrasil ASBL"
    assert_text "250,00"
    screenshot_responsive("administratio-vue-ensemble-structure")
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
