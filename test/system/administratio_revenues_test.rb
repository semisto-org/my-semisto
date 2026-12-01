require "application_system_test_case"

# Administratio (finances) inc. 3 — recettes. Rendu + capture PR.
class AdministratioRevenuesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @hub.revenues.create!(name: "Vente de plants — marché", amount_excl_vat_euros: "320", vat_rate: "0", category: "Ventes", status: "received", payment_method: "cash", date: Date.current)
    @hub.revenues.create!(name: "Subside Région wallonne", amount_excl_vat_euros: "5000", vat_rate: "exempt", category: "Subsides", status: "confirmed", payment_method: "bank_transfer", date: Date.current - 4)
    @hub.revenues.create!(name: "Prestation jardin-forêt", amount_excl_vat_euros: "1200", vat_rate: "21", category: "Prestations", status: "draft", payment_method: "bank_transfer", date: Date.current - 1)
  end

  test "la liste des recettes rend le filtre, le tableau et ses totaux" do
    sign_in_as @user
    visit administratio_revenues_path
    assert_no_selector "[data-testid=revenues-totals]"
    assert_selector "[data-testid=revenues-table]"
    assert_selector "[data-testid=administratio-tab-revenues][aria-current=page]"
    assert_text "Subside Région wallonne"
    assert_text "Espèces"
    screenshot_responsive("administratio-recettes")
  end

  test "saisir une contribution au fonctionnement et la retrouver dans la liste" do
    sign_in_as @user
    visit new_administratio_revenue_path
    js_fill "revenue[name]", "Formation jardin-forêt"
    js_fill "revenue[amount_euros]", "100"
    js_fill "revenue[contribution_euros]", "12,50"
    js_submit "[data-testid=revenue-submit]"
    assert_text "Formation jardin-forêt"
    assert_equal 1_250, @hub.revenues.find_by(name: "Formation jardin-forêt").contribution_cents
    assert_selector "[data-testid=revenue-contribution-cell]", text: /12,50/
    screenshot_responsive("administratio-recette-contribution")
  end

  test "créer une recette depuis le formulaire" do
    sign_in_as @user
    visit new_administratio_revenue_path
    js_fill "revenue[name]", "Cotisation membre"
    js_fill "revenue[amount_euros]", "50"
    js_submit "[data-testid=revenue-submit]"
    assert_text "Cotisation membre"
  end

  test "encoder une recette multi-taux (produit 6 % + livraison 21 %)" do
    sign_in_as @user
    visit new_administratio_revenue_path
    js_fill "revenue[name]", "Vente shop — kit de greffe"
    find("[data-testid=revenue-lines] summary").click
    click_button I18n.t("administratio.revenues.add_line")
    assert_selector "[data-testid=revenue-line-row]", count: 1
    click_button I18n.t("administratio.revenues.add_line")
    assert_selector "[data-testid=revenue-line-row]", count: 2
    # #1350 — chaque saisie refait son `all(…)` SOUS la reprise partagée : trois
    # collections gardées en variables puis consommées six instructions plus loin,
    # c'est la capture périmable de #1344, et l'aperçu temps réel re-rend les
    # lignes à chaque `input`.
    saisir_ligne! 0, "Produit", "50"
    all("[data-testid=revenue-line-rate]")[0].select "6 %"
    saisir_ligne! 1, "Livraison", "10"
    all("[data-testid=revenue-line-rate]")[1].select "21 %"
    js_submit "[data-testid=revenue-submit]"
    assert_text "Vente shop — kit de greffe"
    r = Revenue.find_by(name: "Vente shop — kit de greffe")
    assert r.multi_rate?
    assert_equal 6_510, r.total_incl_vat_cents
    assert_equal 2, r.lines.count
  end

  private

  # #1350 — l'index de la ligne est stable, le NŒUD ne l'est pas : on le retrouve
  # dans le bloc de reprise plutôt que de le tenir en variable.
  def saisir_ligne!(index, libelle, montant)
    { "revenue-line-label" => libelle, "revenue-line-amount" => montant }.each do |testid, valeur|
      sur_le_noeud_vivant!("#{testid} de la ligne #{index}") do
        page.execute_script(
          "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles:true}))",
          all("[data-testid=#{testid}]")[index], valeur
        )
      end
    end
  end
end
