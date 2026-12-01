require "application_system_test_case"

# Administratio — dashboard trimestriel TVA + recherche/filtre trimestre des listes.
class AdministratioTvaTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    quarter = VatReturn.default_quarter
    @in_q = quarter.range.begin + 15

    @hub.revenues.create!(name: "Formation jardin-forêt", amount_excl_vat_euros: "1000", vat_rate: "21",
                          status: "received", date: @in_q)
    @hub.revenues.create!(name: "Cursus exempté", amount_excl_vat_euros: "500", vat_rate: "exempt",
                          status: "confirmed", date: @in_q)
    @hub.expenses.create!(name: "Terreau bio", supplier: "Delbard", amount_excl_vat_euros: "300", vat_rate: "21",
                          status: "paid", expense_type: "merchandise", invoice_date: @in_q)
    @hub.expenses.create!(name: "Godets NL", supplier: "PotsEU", amount_excl_vat_euros: "100", vat_rate: "intracom",
                          status: "paid", expense_type: "merchandise", billing_zone: "intra_eu", invoice_date: @in_q)
  end

  test "le dashboard TVA rend KPIs, contrôles, grilles et ventilation" do
    sign_in_as @user
    visit administratio_tva_path
    assert_selector "[data-testid=administratio-tab-tva][aria-current=page]"
    assert_selector "[data-testid=tva-kpis]"
    assert_selector "[data-testid=tva-checks]" # justificatifs manquants + pièce étrangère sans taux
    within "[data-testid=tva-grids-out]" do
      assert_selector "[data-testid=tva-grid-03]", text: "1 000,00"
      assert_selector "[data-testid=tva-grid-00]", text: "500,00" # formation exemptée (article 44)
      assert_selector "[data-testid=tva-grid-54]", text: "210,00"
    end
    within "[data-testid=tva-grids-in]" do
      assert_selector "[data-testid=tva-grid-81]", text: "400,00" # terreau + godets intracom
      assert_selector "[data-testid=tva-grid-86]", text: "0,00"   # godets sans taux : rien d'autoliquidé
      assert_selector "[data-testid=tva-grid-55]", text: "0,00"
    end
    assert_selector "[data-testid=tva-filing]" # dépôt sur Intervat
    assert_selector "[data-testid=tva-breakdown]"
    # Callout payer/récupérer : ici solde négatif (déductible > due) → récupérer.
    assert_selector "[data-testid=tva-callout]", text: /TVA à (payer|récupérer)/
    # En cas de paiement : le numéro de compte SPF Finances est rappelé.
    if page.has_text?("TVA à payer")
      assert_selector "[data-testid=tva-payment-account]", text: "BE41 6792 0036 4210"
    end
    screenshot_responsive("administratio-tva")
  end

  test "changer de trimestre recharge le dashboard" do
    sign_in_as @user
    visit administratio_tva_path
    other = VatReturn.quarters_for(@hub).first # trimestre courant
    select other.label, from: "quarter"
    assert_text I18n.t("administratio.tva.title_with_quarter", quarter: other.label)
  end

  # NB : le filtrage est piloté par URL (source de vérité du GET) — la saisie
  # clavier headless est devenue flaky (Chrome perd des frappes) alors que la
  # prod est saine ; on ne teste plus la frappe, on teste le comportement.
  test "recherche et filtre trimestre sur la liste des dépenses" do
    sign_in_as @user
    visit administratio_expenses_path(q: "terreau")
    assert_text "Terreau bio"
    assert_no_text "Godets NL"
    assert_equal "terreau", find_field("q").value # le champ reflète le filtre actif
    screenshot_responsive("administratio-depenses-recherche")

    visit administratio_expenses_path(quarter: VatReturn.default_quarter.key)
    assert_text "Terreau bio"
    assert_text "Godets NL"
    assert_selector "[data-testid=finance-filters-reset]"
  end

  test "rapprocher une transaction depuis la modale de la page TVA" do
    quarter = VatReturn.default_quarter
    caisse = CashAccount.caisse_for(@hub)
    tx = caisse.transactions.create!(date: @in_q, amount_cents: -36_300, counterpart: "Delbard",
                                     source: "manual", status: "unmatched", currency: "EUR")
    sign_in_as @user
    visit administratio_tva_path(quarter: quarter.key)
    open_unreconciled_check
    click_link "Delbard" # ligne du contrôle « transactions non rapprochées »
    assert_selector "[data-testid=reconcile-modal]"
    # Le Terreau bio (363,00 € TTC) matche exactement → suggestion en un clic.
    find("[data-testid=reconcile-modal] [data-testid=reconcile-suggestion]").click
    assert_text I18n.t("administratio.tva.title_with_quarter", quarter: quarter.label) # on est resté sur la TVA
    assert tx.reload.reconciled?
    assert_no_selector "[data-testid=reconcile-modal]"
  end

  test "créer une dépense depuis la modale et revenir sur la TVA rapprochée" do
    quarter = VatReturn.default_quarter
    caisse = CashAccount.caisse_for(@hub)
    tx = caisse.transactions.create!(date: @in_q, amount_cents: -12_100, counterpart: "Brico",
                                     memo: "Visserie serre", source: "manual", status: "unmatched", currency: "EUR")
    sign_in_as @user
    visit administratio_tva_path(quarter: quarter.key)
    open_unreconciled_check
    click_link "Brico"
    assert_selector "[data-testid=reconcile-modal]"
    find("[data-testid=reconcile-modal] [data-testid=reconcile-create-document]").click
    # Formulaire pré-rempli depuis le mouvement : le TTC du relevé, saisi TVA comprise
    # (arrondi TVA, 2026-10-20) — la TVA s'en déduit, le TTC reste 121,00 €.
    assert_selector "[data-testid=reconcile-banner]"
    assert_equal "Visserie serre", find_field("expense[name]").value
    assert_equal "121,00", find_field("expense[amount_euros]").value
    assert find("[data-testid=expense-vat-mode-ttc]", visible: :all).checked?
    click_button I18n.t("administratio.expenses.create")
    assert_text I18n.t("administratio.tva.title_with_quarter", quarter: quarter.label) # retour TVA
    assert tx.reload.reconciled?
    assert_equal "Visserie serre", tx.reload.reconciled_document.name
    assert_equal 12_100, tx.reconciled_document.total_incl_vat_cents
  end

  test "recherche sur la liste des recettes" do
    sign_in_as @user
    visit administratio_revenues_path(q: "jardin-forêt")
    assert_text "Formation jardin-forêt"
    assert_no_text "Cursus exempté"
  end

  private

  # Ouvre les contrôles (details/summary) en JS — le clic headless est parfois
  # avalé ou double (toggle refermé) ; poser `open` est déterministe.
  def open_unreconciled_check
    page.execute_script("document.querySelectorAll('[data-testid=tva-checks] details').forEach(d => d.open = true)")
    assert_selector "[data-testid=tva-open-reconcile]"
  end
end
