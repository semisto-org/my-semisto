require "test_helper"

# v2 (F1b) : « En bref » de la lentille Finances par l'API de l'écran
# (`/api/v1/my/finances/overview`). Même garde que la v1 (le droit `financio`
# dans ce hub), mêmes chiffres, chaque montant calculé avec son « D'où vient
# ce chiffre ? » qui retombe sur le chiffre affiché. Personnes fictives.
class ApiMyFinancesOverviewTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  URL = "/api/v1/my/finances/overview".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def page = json["finances_overview"]

  test "sans le droit financio : 403, comme la v1 refuse l'écran" do
    get URL, as: :json
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end

  test "avec le droit : le cadre, le verdict, les chiffres clés, la courbe, les mouvements, les barres et la confiance" do
    financio_grant!(@user)
    get URL, as: :json
    assert_response :success
    frame = page["frame"]
    structure = @world[:structure]
    assert_equal structure.id.to_s, frame["structure_id"]
    assert_equal [ structure.id.to_s, structures(:yggdrasil).id.to_s, "all" ], frame["structures"].map { _1["id"] }
    assert frame["structures"].find { _1["id"] == structures(:yggdrasil).id.to_s }["empty"], "Yggdrasil n'a pas de comptes"
    assert_equal "fresh", frame.dig("freshness", "state")
    assert_equal %w[home treasury ledger poles mileage semos decide unit_costs method], frame["nav"].map { _1["key"] }
    assert_equal "/app/finances?structure_id=#{structure.id}", frame["nav"].first["url"]
    assert_equal "/app/finances/treasury?structure_id=#{structure.id}", frame["nav"].second["url"]
    assert_equal "/app/finances/ledger?structure_id=#{structure.id}", frame["nav"].third["url"]
    assert_equal "/app/finances/poles?structure_id=#{structure.id}", frame["nav"].fourth["url"]
    assert_equal "/app/finances/mileage?structure_id=#{structure.id}", frame["nav"].fifth["url"]
    assert_equal "/app/finances/semos?structure_id=#{structure.id}", frame["nav"][5]["url"]
    assert_equal [ true ], frame["nav"].map { _1["current"] }.uniq.select(&:itself)

    assert_equal I18n.t("financio.home.show.title"), page["title"]
    assert_includes %w[ok watch tight unknown], page.dig("verdict", "key")
    %w[available autonomy result].each { |k| assert page.dig("kpis", k, "value").present?, k }
    assert page.dig("chart", "line").start_with?("M")
    assert_equal 12, page.dig("bars", "items").size
    assert_equal 4, page.dig("trust", "items").size
  end

  test "chaque détail retombe sur le chiffre affiché, et nomme ce qui le fait" do
    financio_grant!(@user)
    get URL, as: :json
    available = page.dig("kpis", "available")
    assert_equal available["value"], available.dig("calcul", "result", "value")
    assert_includes available.dig("calcul", "lines").map { _1["label"] }, "Triodos"
    assert_equal "/app/finances/treasury?structure_id=#{@world[:structure].id}", available.dig("calcul", "links", 0, "url"), "un écran déjà en v2 s'ouvre en v2"
    to_collect = page.dig("kpis", "outstanding", "to_collect")
    assert_equal to_collect["value"], to_collect.dig("calcul", "result", "value")
    assert_match(/Conférence Province/, to_collect.dig("calcul", "lines").map { _1["label"] }.join(" "))
    assert_equal page.dig("kpis", "result", "value"), page.dig("kpis", "result", "calcul", "result", "value")
  end

  # La v1 est retirée (F8) : la garantie « mêmes chiffres » se tient contre le
  # modèle que lisait son écran.
  test "les mêmes chiffres que le modèle de la v1" do
    financio_grant!(@user)
    scope = Financio::Scope.new(hub: @hub, structure: Structure.default_for(@hub))
    treasury = Financio::Treasury.new(scope, freshness: Financio::Freshness.new(scope))
    get URL, as: :json
    assert_equal ApplicationController.helpers.eur(treasury.available_cents), page.dig("kpis", "available", "value")
  end

  test "une structure vide : le cadre et l'explication, aucun zéro" do
    financio_grant!(@user)
    get URL, params: { structure_id: structures(:yggdrasil).id }, as: :json
    assert_response :success
    assert page.dig("frame", "empty")
    assert_equal "empty", page.dig("frame", "freshness", "state")
    assert_nil page["kpis"]
    assert_nil page["verdict"]
  end

  test "toutes les structures : la vue consolidée le dit ; une structure d'un autre hub retombe sur celle du hub" do
    financio_grant!(@user)
    get URL, params: { structure_id: "all" }, as: :json
    assert_equal "all", page.dig("frame", "structure_id")
    assert_equal I18n.t("financio.home.show.consolidated"), page.dig("verdict", "consolidated")
    assert_equal "/app/finances/ledger?structure_id=all", page.dig("moves", "more_url")

    get URL, params: { structure_id: structures(:catalunya_default).id }, as: :json
    assert_equal @world[:structure].id.to_s, page.dig("frame", "structure_id")
  end

  test "un jeton sans le scope financio est refusé, même avec le droit" do
    financio_grant!(@user)
    token = ApiToken.create!(user: @user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    get URL, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :forbidden
  end
end
