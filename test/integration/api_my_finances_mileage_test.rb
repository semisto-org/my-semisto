require "test_helper"

# v2 (F7) : « Nos kilomètres » et « Comment lire ces chiffres » de la lentille
# Finances par l'API de l'écran (`/api/v1/my/finances/mileage`, `/method`).
# Même garde que la v1 (le droit `financio` dans ce hub), mêmes chiffres.
# Personnes fictives.
class ApiMyFinancesMileageTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  MILEAGE = "/api/v1/my/finances/mileage".freeze
  METHOD = "/api/v1/my/finances/method".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  test "sans le droit financio : 403 sur les deux écrans" do
    [ MILEAGE, METHOD ].each do |url|
      get url, as: :json
      assert_response :forbidden
      assert_equal "insufficient_scope", json.dig("error", "code")
    end
  end

  test "Nos kilomètres : les chiffres de la v1, par mois, par mission, par personne" do
    financio_grant!(@user)
    get MILEAGE, params: { period: "rolling" }, as: :json
    assert_response :success
    page = json["finances_mileage"]
    assert_equal "mileage", page["frame"]["nav"].find { _1["current"] }["key"]
    assert_equal [ "rolling" ], page["periods"]["items"].select { _1["current"] }.map { _1["key"] }
    assert_nil page["empty"]

    scope = Financio::Scope.new(hub: @hub, structure: Structure.default_for(@hub))
    mileage = Financio::Mileage.new(scope, range: Financio::Ledger.new(scope, period: "rolling").range)
    kpis = page["kpis"].index_by { _1["key"] }
    assert_equal mileage.total_km.to_s, kpis["km"]["value"].gsub(/\D/, "")
    assert_equal kpis["cost"]["value"], kpis.dig("cost", "calcul", "result", "value")
    assert_equal mileage.missions.first(15).size, page.dig("missions", "rows").size
    assert_equal mileage.drivers.map { _1.user&.full_name }, page.dig("drivers", "items").map { _1["name"] }
    assert_equal mileage.months.size, page.dig("months", "items").size
  end

  test "Nos kilomètres : une période sans km le dit, sans rien d'autre" do
    financio_grant!(@user)
    get MILEAGE, params: { period: "last_year" }, as: :json
    page = json["finances_mileage"]
    assert_equal I18n.t("financio.mileage.show.empty"), page["empty"]
    assert_nil page["kpis"]
  end

  test "Méthode : les sources lues en base, le pont qui retombe sur la lentille, le lexique" do
    financio_grant!(@user)
    get METHOD, as: :json
    assert_response :success
    page = json["finances_method"]
    assert_equal "method", page["frame"]["nav"].find { _1["current"] }["key"]
    bank = page.dig("sources", "items").find { _1["key"] == "bank" }
    assert_equal I18n.t("financio.methodology.show.sources.last", date: I18n.l(Date.current - 1, format: :long)), bank["last"]
    rows = page.dig("bridge", "rows").index_by { _1["key"] }
    assert_equal %w[admin vat unrealized future lens], rows.keys
    assert rows["lens"]["total"]
    assert_match(/1[[:space:]]200/, rows["unrealized"]["expenses"])
    assert_equal 8, page.dig("glossary", "items").size

    get METHOD, params: { structure_id: structures(:yggdrasil).id }, as: :json
    assert_nil json.dig("finances_method", "bridge")
  end

  test "la navigation ouvre ces écrans en v2" do
    financio_grant!(@user)
    get METHOD, as: :json
    nav = json.dig("finances_method", "frame", "nav").index_by { _1["key"] }
    structure = Structure.default_for(@hub)
    assert_equal "/app/finances/mileage?structure_id=#{structure.id}", nav["mileage"]["url"]
    assert_equal "/app/finances/method?structure_id=#{structure.id}", nav["method"]["url"]
  end
end
