require "test_helper"

# v2 (F4) : « Qui fait vivre quoi » de la lentille Finances par l'API de
# l'écran (`/api/v1/my/finances/poles`). Même garde que la v1 (le droit
# `financio` dans ce hub), mêmes chiffres, la cascade qui retombe sur le
# résultat, et les pots des bilans clôturés. Personnes fictives.
class ApiMyFinancesPolesTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  URL = "/api/v1/my/finances/poles".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def page = json["finances_poles"]

  test "sans le droit financio : 403" do
    get URL, as: :json
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end

  test "la cascade, les cartes, les frais communs, chaque montant avec son détail" do
    financio_grant!(@user)
    get URL, params: { period: "rolling" }, as: :json
    assert_response :success
    assert_equal "poles", page["frame"]["nav"].find { _1["current"] }["key"]
    bars = page.dig("waterfall", "bars")
    assert_equal %w[outside common result], bars.last(3).map { _1["kind"] }
    # Le détail retombe sur le montant affiché (au signe près, comme en v1).
    bars.each { |bar| assert_equal bar["value"].delete("+−-"), bar.dig("calcul", "result", "value").delete("+−-"), bar["label"] }
    bars.each { |bar| assert_operator bar["bottom"] + bar["height"], :<=, page.dig("waterfall", "height") + 2 }

    design = page["cards"].find { _1["label"] == "Design Lab" }
    assert_not design["unlinked"]
    assert_equal %w[revenues direct contribution], design["figures"].map { _1["key"] }
    assert design["figures"].all? { _1["calcul"] }
    assert design["hours"], "Design Lab a des heures déclarées"

    assurances = page.dig("common", "items").find { _1["label"] == "Assurances" }
    assert_equal "/app/finances/records?category=Assurances&kind=expenses&period=rolling&pole=none&structure_id=#{@world[:structure].id}", assurances["url"]
  end

  # La v1 est retirée (F8) : la garantie « mêmes chiffres » se tient contre le
  # modèle que lisait son écran.
  test "les mêmes chiffres que le modèle de la v1" do
    financio_grant!(@user)
    scope = Financio::Scope.new(hub: @hub, structure: Structure.default_for(@hub))
    poles = Financio::Poles.new(scope, range: Financio::Ledger.new(scope).range)
    get URL, as: :json
    assert_equal ApplicationController.helpers.eur(poles.result_cents, signed: true), page.dig("waterfall", "bars").last["value"]
  end

  test "un détail qui mène à un écran déjà en v2 s'ouvre en v2" do
    financio_grant!(@user)
    get URL, params: { period: "rolling" }, as: :json
    common = page.dig("waterfall", "bars").find { _1["kind"] == "common" }
    url = common.dig("calcul", "links", 0, "url")
    assert url.start_with?("/app/finances/records?"), url
    assert_includes url, "common=1"
  end

  test "une structure vide : le cadre et les pots, sans cascade" do
    financio_grant!(@user)
    get URL, params: { structure_id: structures(:yggdrasil).id }, as: :json
    assert page.dig("frame", "empty")
    assert_nil page["waterfall"]
    assert_equal false, page.dig("pots", "any")
    assert_equal I18n.t("financio.poles.show.pots.empty"), page.dig("pots", "empty")
  end
end
