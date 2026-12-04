require "test_helper"

# v2 (F6) : « Décider ensemble » et « Coûts et budget » de la lentille Finances
# par l'API de l'écran (`/api/v1/my/finances/decide`, `/unit_costs`). Même
# garde que la v1 (le droit `financio` dans ce hub), mêmes signaux, mêmes
# chiffres ; le brouillon « Et si… ? » reçoit la projection de la Trésorerie
# et ne s'enregistre nulle part. Personnes fictives.
class ApiMyFinancesDecideTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  DECIDE = "/api/v1/my/finances/decide".freeze
  COSTS = "/api/v1/my/finances/unit_costs".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  test "sans le droit financio : 403 sur les deux écrans" do
    [ DECIDE, COSTS ].each do |url|
      get url, as: :json
      assert_response :forbidden
      assert_equal "insufficient_scope", json.dig("error", "code")
    end
  end

  test "Décider : les signaux de la v1, le brouillon partant de la projection, les gestes" do
    financio_grant!(@user)
    get DECIDE, as: :json
    assert_response :success
    page = json["finances_decide"]
    assert_equal "decide", page["frame"]["nav"].find { _1["current"] }["key"]
    assert_equal I18n.t("financio.decide.show.title"), page["title"]

    structure = Structure.default_for(@hub)
    scope = Financio::Scope.new(hub: @hub, structure: structure)
    treasury = Financio::Treasury.new(scope, freshness: Financio::Freshness.new(scope))
    expected = Financio::Signals.new(scope, treasury: treasury).all
    assert_equal expected.map { _1.key.to_s }, page.dig("signals", "items").map { _1["key"] }
    late = page.dig("signals", "items").find { _1["key"] == "late_receivables" }
    assert_equal "act", late["level"]
    assert_equal I18n.t("financio.decide.show.levels.act"), late["level_label"]
    assert late["items"].any?

    simulator = page["simulator"]
    assert_equal treasury.safety_threshold_cents, simulator["threshold_cents"]
    assert_equal treasury.projection.map(&:end_cents), simulator["months"].map { _1["end_cents"] }
    assert_equal 3, simulator["months"].size

    actions = page["actions"]
    assert_equal "/app/finances/planned-expenses/new?structure_id=#{structure.id}", actions["planned_url"]
  end

  test "Décider : une structure sans comptes n'a pas de brouillon" do
    financio_grant!(@user)
    get DECIDE, params: { structure_id: structures(:yggdrasil).id }, as: :json
    assert_response :success
    assert_nil json.dig("finances_decide", "simulator")
  end

  test "Coûts et budget : formations, m², projet de budget, et l'export qui reste celui de Rails" do
    financio_grant!(@user)
    get COSTS, as: :json
    assert_response :success
    page = json["finances_unit_costs"]
    assert_equal "unit_costs", page["frame"]["nav"].find { _1["current"] }["key"]

    structure = Structure.default_for(@hub)
    unit_costs = Financio::UnitCosts.new(Financio::Scope.new(hub: @hub, structure: structure))
    assert_equal unit_costs.trainings.map { _1.project.name }, page.dig("trainings", "rows").map { _1["name"] }
    assert_equal unit_costs.designs_with_area.map { _1.project.name }, page.dig("designs", "rows").map { _1["name"] }
    assert_equal I18n.t("financio.unit_costs.show.budget.title", year: unit_costs.budget_year), page.dig("budget", "title")
    assert_equal unit_costs.budget_lines.size, page.dig("budget", "poles").sum { _1["lines"].size }
    assert_equal "/financio/budget?structure_id=#{structure.id}", page.dig("budget", "export_url")

    get page.dig("budget", "export_url")
    assert_response :success
    assert_includes response.body, "Pôle;Type;Catégorie"
  end

  # Pôle et catégorie sont saisis à la main : dans l'export, un texte qui
  # commencerait par = + - @ est neutralisé, le tableur l'affiche tel quel.
  test "l'export du budget ne laisse passer aucune formule" do
    financio_grant!(@user)
    pole = financio_pole!(@hub, "formule", "=HYPERLINK(\"x\")")
    depense = @hub.expenses.create!(name: "Piège", category: "@SUM(A1)", amount_excl_vat_cents: 10_000, vat_rate: "0", status: "paid",
                                    invoice_date: Date.current - 2, structure: Structure.default_for(@hub))
    depense.pole_ids = [ pole.id ]
    get financio_budget_path(format: :csv)
    assert_response :success
    ligne = response.body.lines.find { _1.include?("HYPERLINK") }
    assert ligne, "la ligne du pôle piégé est exportée"
    cellules = ligne.parse_csv(col_sep: ";")
    assert_equal "'=HYPERLINK(\"x\")", cellules[0]
    assert_equal "'@SUM(A1)", cellules[2]
  end

  test "les liens de détail et la navigation ouvrent ces écrans en v2" do
    financio_grant!(@user)
    get DECIDE, as: :json
    nav = json.dig("finances_decide", "frame", "nav").index_by { _1["key"] }
    structure = Structure.default_for(@hub)
    assert_equal "/app/finances/decide?structure_id=#{structure.id}", nav["decide"]["url"]
    assert_equal "/app/finances/costs-and-budget?structure_id=#{structure.id}", nav["unit_costs"]["url"]
  end
end
