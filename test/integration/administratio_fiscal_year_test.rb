require "test_helper"

# 2026-10-22 (Michael) — l'EXERCICE de travail choisi dans la barre d'Administratif :
# retenu d'un écran à l'autre, il borne les listes, les rapports et les badges.
class AdministratioFiscalYearTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @annee = Date.current.year
  end

  def depense(name, le:, status: "processing")
    @hub.expenses.create!(name: name, amount_excl_vat_euros: "10", vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: le)
  end

  test "le choix tient d'un écran à l'autre, et « tous les exercices » lève le filtre" do
    # La page TVA est celle de l'écran React : la barre se lit sur une autre page v1 encore servie (l'Échéancier, en `?ancienne=1`).
    get administratio_reconciliation_path(exercice: @annee - 1)
    get administratio_deadlines_path(ancienne: 1)
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee - 1}"

    get administratio_reconciliation_path(exercice: "tous")
    get administratio_deadlines_path(ancienne: 1)
    assert_select "[data-testid=administratio-exercice-nom]", text: "Tous les exercices"

    # La redirection de la page TVA emporte le choix retenu (l'année de la barre, ou `tous`).
    structure = Structure.default_for(@hub)
    get administratio_tva_path(quarter: "#{@annee}-T2")
    assert_redirected_to "/app/administration/vat?fiscal_year=all&quarter=#{@annee}-T2&structure_id=#{structure.id}"
    get administratio_reconciliation_path(exercice: @annee)
    get administratio_tva_path(quarter: "#{@annee}-T2")
    assert_redirected_to "/app/administration/vat?fiscal_year=#{@annee}&quarter=#{@annee}-T2&structure_id=#{structure.id}"
  end

  test "le rapprochement et son badge ne comptent que les mouvements de l'exercice" do
    account = CashAccount.cash_register_for(@hub)
    account.transactions.create!(date: Date.new(@annee, 3, 1), direction: "out", amount_euros: "12", counterpart: "Cette année")
    account.transactions.create!(date: Date.new(@annee - 1, 3, 1), direction: "out", amount_euros: "15", counterpart: "L'an passé")
    # La barre se lit sur une page v1 qui reste servie (l'Échéancier en `?ancienne=1`) : la page Rapprochement est celle de l'écran React.
    get administratio_deadlines_path(ancienne: 1)
    assert_select "[data-testid=reconcile-badge]", text: "1"
    get administratio_deadlines_path(ancienne: 1, exercice: "tous")
    assert_select "[data-testid=reconcile-badge]", text: "2"
  end

  test "un trimestre TVA demandé par lien emmène l'exercice avec lui" do
    structure = Structure.default_for(@hub)
    get administratio_tva_path(exercice: @annee)
    get administratio_tva_path(quarter: "#{@annee - 1}-T4")
    assert_redirected_to "/app/administration/vat?fiscal_year=#{@annee - 1}&quarter=#{@annee - 1}-T4&structure_id=#{structure.id}"
    get administratio_deadlines_path(ancienne: 1)
    assert_select "[data-testid=administratio-exercice-nom]", text: "Exercice #{@annee - 1}"
  end

  # Les Membres (écran React) le disent aussi : `Membres.test.tsx`, « la barre dit que l'exercice n'est pas lu ici ».
  test "un écran sans date le dit" do
    # Un formulaire v1 refusé se réaffiche (la page de la vente : une page v1 encore servie, qui ne lit pas l'exercice).
    post administratio_sales_path, params: { sale: { sold_at: Date.current, payment_method: "cash" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=administratio-exercice]", text: /Non filtré ici/
  end

  test "un exercice clôturé se signale" do
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(@annee, 12, 31))
    past = structure.fiscal_years.find_by(starts_on: Date.new(@annee - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(@annee - 1, 1, 1), ends_on: Date.new(@annee - 1, 12, 31))
    past.update_columns(status: "closed")
    get administratio_deadlines_path(ancienne: 1, year: @annee - 1, structure_id: structure.id)
    assert_select "[data-testid=administratio-exercice]", text: /Clôturé/
  end

  test "changer d'exercice depuis la page d'un exercice ouvre celui de la même structure" do
    structure = Structure.default_for(@hub)
    depense("Ancienne", le: Date.new(@annee - 1, 5, 1)).update_columns(structure_id: structure.id)
    years = FiscalYear.ensure_for(structure)
    current = years.find { |y| y.starts_on.year == @annee }
    past = years.find { |y| y.starts_on.year == @annee - 1 }
    get administratio_fiscal_year_path(current, exercice: @annee - 1)
    assert_redirected_to administratio_fiscal_year_path(past)
  end
end
