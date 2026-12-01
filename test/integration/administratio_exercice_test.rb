require "test_helper"

# 2026-10-22 (Michael) — l'EXERCICE de travail choisi dans la barre d'Administratif :
# retenu d'un écran à l'autre, il borne les listes, les rapports et les badges.
class AdministratioExerciceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @annee = Date.current.year
  end

  def depense(nom, le:, status: "processing")
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: "10", vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: le)
  end

  test "sans choix, l'exercice en cours : la barre le dit et la liste s'y borne" do
    depense("Facture de cette année", le: Date.new(@annee, 2, 1))
    depense("Facture de l'an passé", le: Date.new(@annee - 1, 11, 1))
    get administratio_expenses_path
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee}"
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /cette année/
  end

  test "le choix tient d'un écran à l'autre, et « tous les exercices » lève le filtre" do
    depense("Facture de cette année", le: Date.new(@annee, 2, 1))
    depense("Facture de l'an passé", le: Date.new(@annee - 1, 11, 1))
    get administratio_revenues_path(exercice: @annee - 1)
    get administratio_expenses_path
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee - 1}"
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /an passé/

    get administratio_expenses_path(exercice: "tous")
    assert_select "[data-testid=administratio-exercice-nom]", text: "Tous les exercices"
    assert_select "[data-testid=expense-row]", count: 2
  end

  test "le menu propose les années, l'écran courant et lâche les filtres de période" do
    depense("Ancienne", le: Date.new(@annee - 2, 5, 1))
    get administratio_expenses_path(quarter: "#{@annee}-T1", q: "x")
    assert_select "[data-testid=administratio-exercice-choix]", minimum: 4 do |liens|
      cible = liens.find { |a| a.text.include?("Exercice #{@annee - 2}") }
      assert cible
      assert_match "exercice=#{@annee - 2}", cible["href"]
      assert_match "q=x", cible["href"]
      assert_no_match(/quarter=/, cible["href"])
    end
  end

  test "le filtre trimestre ne propose que les trimestres de l'exercice" do
    depense("Ancienne", le: Date.new(@annee - 1, 5, 1))
    get administratio_expenses_path(exercice: @annee - 1)
    assert_select "[data-testid=finance-quarter] option[value='#{@annee - 1}-T2']"
    assert_select "[data-testid=finance-quarter] option[value='#{@annee}-T1']", count: 0
  end

  test "le rapprochement et son badge ne comptent que les mouvements de l'exercice" do
    compte = CashAccount.caisse_for(@hub)
    compte.transactions.create!(date: Date.new(@annee, 3, 1), direction: "out", amount_euros: "12", counterpart: "Cette année")
    compte.transactions.create!(date: Date.new(@annee - 1, 3, 1), direction: "out", amount_euros: "15", counterpart: "L'an passé")
    get administratio_reconciliation_path
    assert_select "[data-testid=reconcile-badge]", text: "1"
    get administratio_reconciliation_path(exercice: "tous")
    assert_select "[data-testid=reconcile-badge]", text: "2"
  end

  test "un trimestre TVA demandé par lien emmène l'exercice avec lui" do
    get administratio_tva_path(exercice: @annee)
    get administratio_tva_path(quarter: "#{@annee - 1}-T4")
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee - 1}"
    get administratio_expenses_path
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee - 1}"
  end

  test "un écran sans date le dit" do
    get administratio_products_path
    assert_select "[data-testid=administratio-exercice]", text: /Non filtré ici/
  end

  test "un exercice clôturé se signale" do
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(@annee, 12, 31))
    passe = structure.fiscal_years.find_by(starts_on: Date.new(@annee - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(@annee - 1, 1, 1), ends_on: Date.new(@annee - 1, 12, 31))
    passe.update_columns(status: "closed")
    get administratio_expenses_path(exercice: @annee - 1)
    assert_select "[data-testid=administratio-exercice]", text: /Clôturé/
  end

  test "changer d'exercice depuis la page d'un exercice ouvre celui de la même structure" do
    structure = Structure.default_for(@hub)
    depense("Ancienne", le: Date.new(@annee - 1, 5, 1)).update_columns(structure_id: structure.id)
    annees = FiscalYear.ensure_for(structure)
    courant = annees.find { |y| y.starts_on.year == @annee }
    passe = annees.find { |y| y.starts_on.year == @annee - 1 }
    get administratio_fiscal_year_path(courant, exercice: @annee - 1)
    assert_redirected_to administratio_fiscal_year_path(passe)
  end
end
