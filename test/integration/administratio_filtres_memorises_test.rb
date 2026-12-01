require "test_helper"

# 2026-10-22 (Michael) — les filtres des Dépenses et des Recettes sont conservés
# quand on revient sur la liste (barre, retour d'une pièce, après modification),
# et « Effacer les filtres » les oublie vraiment.
class AdministratioFiltresMemorisesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
  end

  def recette(nom, pole: nil, status: "confirmed")
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: "10", vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: Date.current, pole: pole)
  end

  def depense(nom, status: "processing")
    @hub.expenses.create!(name: nom, supplier: "Fournisseur", amount_excl_vat_euros: "10", vat_rate: "0",
                          status: status, invoice_date: Date.current)
  end

  test "revenir sur les Recettes par l'adresse nue rend les filtres retenus" do
    recette("Formation", pole: @academy)
    recette("Don")
    get administratio_revenues_path(pole_id: @academy.id, q: "Form")
    assert_select "[data-testid=revenue-row]", count: 1

    get administratio_revenues_path
    assert_redirected_to administratio_revenues_path(pole_id: @academy.id, q: "Form")
    follow_redirect!
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Formation/
  end

  test "la modification d'une dépense ramène sur la liste filtrée" do
    a_payer = depense("Facture terreau", status: "ready_for_payment")
    depense("Facture outils")
    get administratio_expenses_path(status: "ready_for_payment")
    patch administratio_expense_path(a_payer), params: { expense: { name: "Facture terreau bio" } }
    assert_redirected_to administratio_expenses_path
    follow_redirect!
    assert_redirected_to administratio_expenses_path(status: "ready_for_payment")
    follow_redirect!
    assert_select "[data-testid=expense-row]", count: 1
  end

  test "« Effacer les filtres » oublie les filtres : la liste nue ne les remet plus" do
    recette("Formation", pole: @academy)
    recette("Don")
    get administratio_revenues_path(pole_id: @academy.id)
    assert_select "[data-testid=finance-filters-reset][href=?]", administratio_revenues_path(filtres: "aucun")

    get administratio_revenues_path(filtres: "aucun")
    assert_response :success
    assert_select "[data-testid=revenue-row]", count: 2
    get administratio_revenues_path
    assert_response :success
    assert_select "[data-testid=revenue-row]", count: 2
  end

  test "les filtres sont retenus par liste : ceux des Recettes ne filtrent pas les Dépenses" do
    get administratio_revenues_path(pole_id: @academy.id)
    get administratio_expenses_path
    assert_response :success
  end

  test "la structure de la barre et le panneau ouvert voyagent avec les filtres rendus" do
    structure = @hub.structures.ordered.first || Structure.default_for(@hub)
    get administratio_revenues_path(q: "Form")
    get administratio_revenues_path(structure_id: structure.id, piece: 42)
    assert_redirected_to administratio_revenues_path(structure_id: structure.id, piece: 42, q: "Form")
  end

  test "changer d'exercice depuis la liste oublie le trimestre retenu, garde le reste" do
    get administratio_revenues_path(q: "Form", quarter: "#{Date.current.year}-Q1")
    get administratio_revenues_path(exercice: Date.current.year - 1)
    assert_redirected_to administratio_revenues_path(exercice: Date.current.year - 1, q: "Form")
  end
end
