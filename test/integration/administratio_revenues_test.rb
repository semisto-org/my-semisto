require "test_helper"

# Administratio (finances) inc. 3 — les RECETTES : HT + TVA → TTC, statut, mode
# d'encaissement, et crédit de caisse auto quand encaissée en espèces.
class AdministratioRevenuesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "la liste des recettes rend l'en-tête et les totaux" do
    get administratio_revenues_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.revenues.title")
    assert_select "[data-testid=revenues-totals]", false # résumé retiré le 2026-11-02 : le pied du tableau totalise
  end

  test "créer une recette calcule la TVA et le TTC" do
    assert_difference -> { @hub.revenues.count }, 1 do
      post administratio_revenues_path, params: { revenue: {
        name: "Prestation design", amount_excl_vat_euros: "100", vat_rate: "21",
        payment_method: "bank_transfer", status: "confirmed", date: Date.current
      } }
    end
    rev = @hub.revenues.order(:id).last
    assert_equal 2100, rev.vat_cents
    assert_equal 12100, rev.total_incl_vat_cents
  end

  test "une recette encaissée en espèces crédite la caisse (du TTC)" do
    caisse = CashAccount.caisse_for(@hub)
    post administratio_revenues_path, params: { revenue: {
      name: "Vente de plants", amount_excl_vat_euros: "200", vat_rate: "0",
      payment_method: "cash", status: "received", date: Date.current
    } }
    rev = @hub.revenues.order(:id).last
    assert rev.cash_transaction_id.present?
    assert_equal 20000, rev.cash_transaction.amount_cents
    assert_equal "cash_revenue", rev.cash_transaction.source
    assert_equal 20000, caisse.balance_cents
  end

  test "repasser une recette cash en virement retire le crédit de caisse" do
    rev = @hub.revenues.create!(name: "X", amount_excl_vat_euros: "10", vat_rate: "0", payment_method: "cash", status: "received")
    assert_equal 1000, CashAccount.caisse_for(@hub).balance_cents
    patch administratio_revenue_path(rev), params: { revenue: { payment_method: "bank_transfer" } }
    assert_nil rev.reload.cash_transaction_id
    assert_equal 0, CashAccount.caisse_for(@hub).balance_cents
  end

  test "dépense cash + recette cash : le solde de caisse combine les deux" do
    caisse = CashAccount.caisse_for(@hub)
    @hub.revenues.create!(name: "Vente", amount_excl_vat_euros: "50", vat_rate: "0", payment_method: "cash", status: "received")
    @hub.expenses.create!(name: "Achat", amount_excl_vat_euros: "20", vat_rate: "0", payment_type: "cash", status: "paid")
    assert_equal 3000, caisse.balance_cents # +5000 − 2000
  end

  test "filtrer par statut" do
    @hub.revenues.create!(name: "RCV-ALPHA", amount_excl_vat_euros: "10", vat_rate: "0", status: "received", payment_method: "bank_transfer")
    @hub.revenues.create!(name: "RCV-ZETA", amount_excl_vat_euros: "10", vat_rate: "0", status: "draft", payment_method: "bank_transfer")
    get administratio_revenues_path(status: "received")
    assert_match "RCV-ALPHA", response.body
    assert_no_match "RCV-ZETA", response.body
  end

  test "isolation hub : recette d'un autre hub → 404" do
    other = hubs(:catalunya).revenues.create!(name: "Autre", amount_excl_vat_euros: "1", vat_rate: "0", payment_method: "bank_transfer")
    get edit_administratio_revenue_path(other)
    assert_response :not_found
  end

  # 2026-09-28 — une facture de design se rattache à son projet (et à plusieurs).
  test "le formulaire ventile une recette sur un ou plusieurs projets, design compris" do
    design = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    academy = Project.create!(hub: @hub, name: "Cursus 2026", kind: "academy", creator: @user)
    get new_administratio_revenue_path
    assert_select "[data-testid=revenue-allocations] option", text: "Jardin Dupont"
    assert_select "[data-testid=revenue-allocations] option", text: "Cursus 2026"

    post administratio_revenues_path, params: { revenue: {
      name: "Facture design", amount_excl_vat_euros: "1000", vat_rate: "21", payment_method: "bank_transfer",
      status: "confirmed", date: Date.current,
      allocations_attributes: { "0" => { project_id: design.id, amount_euros: "800" },
                                "1" => { project_id: academy.id, amount_euros: "200", note: "atelier" } }
    } }
    rev = @hub.revenues.order(:id).last
    assert_equal({ design.id => 80_000, academy.id => 20_000 }, rev.allocations.pluck(:project_id, :amount_cents).to_h)

    get administratio_revenue_path(rev)
    assert_select "[data-testid=revenue-detail-allocations]", text: /Jardin Dupont/

    # Édition : retirer une ligne, corriger l'autre.
    first = rev.allocations.find_by(project: design)
    second = rev.allocations.find_by(project: academy)
    patch administratio_revenue_path(rev), params: { revenue: { allocations_attributes: {
      "0" => { id: first.id, project_id: design.id, amount_euros: "1000" },
      "1" => { id: second.id, _destroy: "1" }
    } } }
    assert_equal [ [ design.id, 100_000 ] ], rev.reload.allocations.pluck(:project_id, :amount_cents)
  end

  test "une ventilation qui dépasse le HT est refusée, formulaire ré-affiché" do
    design = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    assert_no_difference -> { @hub.revenues.count } do
      post administratio_revenues_path, params: { revenue: {
        name: "Trop", amount_excl_vat_euros: "100", vat_rate: "21", payment_method: "bank_transfer",
        allocations_attributes: { "0" => { project_id: design.id, amount_euros: "150" } }
      } }
    end
    assert_response :unprocessable_entity
    assert_match "dépasse le montant HT de la recette", response.body
  end

  # Arrondi TVA (2026-10-20) — R-2026-0138 : 100,00 € TTC saisi TVAC reste 100,00 €.
  test "une recette saisie TVA comprise garde son TTC au cent" do
    post administratio_revenues_path, params: { revenue: {
      name: "Formation", amount_euros: "100", vat_included: "true", vat_rate: "21",
      payment_method: "bank_transfer", status: "confirmed", date: Date.current
    } }
    rev = @hub.revenues.order(:id).last
    assert rev.vat_included?
    assert_equal [ 8_264, 1_736, 10_000 ], [ rev.amount_excl_vat_cents, rev.vat_cents, rev.total_incl_vat_cents ]

    get edit_administratio_revenue_path(rev)
    assert_select "[data-testid=revenue-vat-mode-ttc][checked]"
    assert_select "[data-testid=revenue-ht][value='100,00']"
  end
end
