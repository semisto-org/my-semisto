require "test_helper"

# 2026-10-24 (Michael) — Finances › Design Lab : le bénéfice net de chaque
# projet TERMINÉ, comparé aux autres. Facturé HT − dépenses ventilées (plants,
# freelances…) ; le temps de l'équipe n'est pas déduit, même avec un taux.
class DesignLabNetProfitTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def finished!(name, invoiced_cents:, hours: 0, expenses_cents: 0)
    project = Project.create!(hub: @hub, name: name, kind: "design", creator: users(:one), access: "all_access",
                              pole: @world[:design], design_phase: "completed")
    @hub.revenues.create!(name: "Facture #{name}", amount_excl_vat_cents: invoiced_cents, vat_rate: "0", status: "received",
                          payment_method: "bank_transfer", date: Date.current - 30, project: project, pole: @world[:design],
                          category: "Design", structure: @world[:structure])
    if expenses_cents.positive?
      expense = @hub.expenses.create!(name: "Plants #{name}", amount_excl_vat_cents: expenses_cents, vat_rate: "0", status: "paid",
                                      invoice_date: Date.current - 25, category: "Plants", structure: @world[:structure])
      expense.allocations.create!(project: project, amount_cents: expenses_cents)
    end
    financio_timesheet!(project, user: users(:one), hours: hours, on: Date.current - 40) if hours.positive?
    project
  end

  test "seuls les projets terminés, du plus au moins rentable, pertes à gauche du zéro" do
    finished!("Verger d'Erpent", invoiced_cents: 500_000, hours: 20, expenses_cents: 100_000)
    finished!("Haie de Godinne", invoiced_cents: 100_000, hours: 30, expenses_cents: 150_000)
    Financio::Settings.update!(@hub, reference_hourly_rate_cents: 6_000)

    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-net-chart]" do
      rows = css_select("[data-testid=financio-dl-net-row]")
      assert_equal 2, rows.size, "Chapelle (en mise en œuvre) n'est pas terminée"
      # 5 000 − 1 000 = +4 000 ; 1 000 − 1 500 = −500 — le taux de 60 €/h ne joue pas
      assert_equal [ 400_000, -50_000 ], rows.map { _1["data-net-cents"].to_i }
      assert_match "Verger d'Erpent", rows.first.text
      assert_match(/\+4[[:space:]]000/, rows.first.text)
      assert_match(/−500/, rows.last.text)
      assert_select "[data-testid=financio-dl-net-tooltip]", text: /20[[:space:]]h passées, non déduites/
    end
  end

  test "l'écran dit ce qui est déduit, et que le temps ne l'est pas" do
    finished!("Verger d'Erpent", invoiced_cents: 500_000, hours: 20, expenses_cents: 100_000)
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-net-row][data-net-cents=?]", "400000"
    assert_select "[data-testid=financio-dl-net-chart]", text: /freelances.*pas déduit/m
  end

  test "un projet terminé sans recette n'est pas une perte : il est compté à part" do
    Project.create!(hub: @hub, name: "Mare de Spontin", kind: "design", creator: users(:one), access: "all_access",
                    pole: @world[:design], design_phase: "completed").tap do |p|
      financio_timesheet!(p, user: users(:one), hours: 5, on: Date.current - 3)
    end
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-net-row]", count: 0
    assert_select "[data-testid=financio-dl-net-chart]", text: /Aucun projet terminé/
    assert_select "[data-testid=financio-dl-net-missing]", count: 0 # pas de note sans graphique

    finished!("Verger d'Erpent", invoiced_cents: 500_000)
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-net-row]", count: 1
    assert_select "[data-testid=financio-dl-net-missing]", text: /1 projet terminé/
  end

  # 2026-10-24 (Michael) — dans le tableau, une seule colonne dit où en est le
  # bénéfice de chaque projet, en cours ou terminé : facturé face aux dépenses.
  test "le tableau montre le bénéfice de chaque projet en une colonne" do
    get conceptio_reporting_path
    # Chapelle (en cours) : 9 200 facturés − 1 850 de dépenses
    assert_select "[data-testid=financio-dl-row] [data-testid=financio-dl-balance][data-net-cents=?]", "735000",
                  text: /\+7[[:space:]]350.*de bénéfice.*9[[:space:]]200.*facturés.*1[[:space:]]850.*de dépenses/m
  end

  # 2026-10-24 (Michael) — un projet en phase « Terminé » ne figure JAMAIS parmi
  # les projets en cours, même archivé ou porteur d'un autre état.
  test "un projet terminé n'est jamais dans le groupe « En cours »" do
    finished!("Verger d'Erpent", invoiced_cents: 500_000, expenses_cents: 100_000)
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-group-in_progress-rows] [data-testid=financio-dl-row]", count: 1, text: /Chapelle/
    assert_select "[data-testid=financio-dl-group-in_progress-rows]", text: /Erpent/, count: 0
    assert_select "[data-testid=financio-dl-group-completed-rows] [data-testid=financio-dl-row]", count: 1, text: /Erpent/
    assert_select "[data-testid=financio-dl-group-completed]", text: /Terminé · 1 projet/
  end
end
