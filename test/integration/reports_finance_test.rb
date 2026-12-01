require "test_helper"

# ISC-39b — rapport financier branché sur les VRAIES écritures Administratio.
# Le stub compta de l'écran Rapports disparaît avec ce test.
class ReportsFinanceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @year = Date.current.year
    @design = @hub.poles.create!(label: "Design Lab", position: 1)
    @academy = @hub.poles.create!(label: "Academy", position: 2)
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def expense(cents:, poles: [], project: nil, date: Date.new(@year, 3, 1))
    e = @hub.expenses.create!(name: "Achat", amount_excl_vat_cents: cents, invoice_date: date)
    poles.each { |p| e.expense_poles.create!(pole: p) }
    e.allocations.create!(project: project, amount_cents: cents) if project
    e
  end

  def revenue(cents:, pole: nil, project: nil, date: Date.new(@year, 3, 1))
    @hub.revenues.create!(name: "Vente", amount_excl_vat_cents: cents, date: date, pole: pole, project: project)
  end

  test "the finance report totals real expenses and revenues" do
    expense(cents: 30_000)
    revenue(cents: 100_000)

    get finance_report_path(year: @year)

    assert_response :success
    assert_select "[data-testid=total-expenses]", text: /300,00/
    assert_select "[data-testid=total-revenues]", text: /1 000,00/
    assert_select "[data-testid=balance]", text: /700,00/
  end

  # La convention qui rend le rapport additif : deux pôles → moitié chacun.
  test "an expense on two poles is split evenly between them" do
    expense(cents: 20_000, poles: [ @design, @academy ])

    get finance_report_path(year: @year)

    assert_response :success
    assert_select "[data-testid=finance-by-pole] [data-testid=finance-line]", count: 2
    assert_select "[data-testid=finance-by-pole]", text: /100,00/
  end

  # Un total qui ne se recompose pas est un rapport qui ment : on annonce le reste.
  test "expenses without a pole are announced, not hidden" do
    expense(cents: 50_000)

    get finance_report_path(year: @year)

    assert_select "[data-testid=unallocated-note]"
  end

  # Les lectures « par projet » passent par les allocations, jamais par le miroir
  # `expenses.project_id` (déprécié).
  test "by-project uses allocations" do
    expense(cents: 40_000, project: @project)
    revenue(cents: 90_000, project: @project)

    get finance_report_path(year: @year)

    assert_select "[data-testid=finance-by-project] [data-testid=finance-line]", count: 1
    assert_select "[data-testid=finance-by-project]", text: /Verger nord/
  end

  test "the year filter excludes other exercises" do
    expense(cents: 70_000, date: Date.new(@year - 1, 6, 1))

    get finance_report_path(year: @year)

    assert_select "[data-testid=total-expenses]", text: /0,00/
  end

  # Le stub a disparu de l'écran Rapports : il pointe vers le vrai rapport.
  test "the reports index links to the finance report instead of a stub" do
    get reports_path

    assert_response :success
    assert_select "[data-testid=open-finance-report]"
    assert_no_match "alimenté par", response.body
  end

  # ISC-39b, volet activités — RENVOI plutôt que duplication (décision Michael
  # 2026-07-27) : recopier le bilan Academio ici créerait deux chiffres pour une
  # même réalité.
  test "the finance report refers to the Academio balance instead of duplicating it" do
    get finance_report_path

    assert_response :success
    assert_select "[data-testid=academy-referral]"
    assert_select "[data-testid=open-academy-finances][href=?]", academio_finances_path
  end
end
