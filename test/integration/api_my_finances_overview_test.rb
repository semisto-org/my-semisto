require "test_helper"

# v2 (F1b) : « En bref » de la lentille Finances par l'API de l'écran
# (`/api/v1/my/finances/overview`). Même garde que la v1 (le droit `financio`
# dans ce hub), mêmes chiffres, chaque montant calculé avec son « D'où vient
# ce chiffre ? » qui retombe sur le chiffre affiché. Personnes fictives.
class ApiMyFinancesOverviewTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  URL = "/api/v1/my/finances/overview".freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # le décor se pose autour d'aujourd'hui : tout doit tenir dans une année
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
    assert_not frame.key?("nav"), "les onglets vivent dans l'écran"

    assert_equal I18n.t("financio.home.show.title"), page["title"]
    assert_includes %w[ok watch tight unknown], page.dig("verdict", "key")
    %w[available autonomy result to_collect].each { |k| assert page.dig("kpis", k, "value").present?, k }
    items = page.dig("months", "items")
    assert_equal Date.current.month + 3, items.size
    assert_equal 3, items.count { _1["projected"] }
    assert(items.all? { _1["revenues"].between?(0, 100) && _1["expenses"].between?(0, 100) })
    assert_equal 0, page.dig("months", "ticks", 0, "percent")
    assert_equal 100, page.dig("months", "ticks", -1, "percent")
    assert_equal Date.current.year, page["year"]
    assert_equal Date.current.year, page["years"].first
  end

  test "par pôle : les résultats s'additionnent au résultat de l'année, ce qui n'a pas de pôle compris" do
    financio_grant!(@user)
    get URL, as: :json
    rows = page.dig("poles", "rows")
    assert_equal [ "Design Lab", "Academy" ].sort, rows.reject { _1["color"].nil? }.map { _1["label"] }.sort
    cents = ->(text) { text.tr("−", "-").gsub(/[^\d-]/, "").to_i }
    assert_in_delta cents.(page.dig("kpis", "result", "value")), rows.sum { cents.(_1["result"]) }, rows.size
  end

  test "à décider : le retard, la dépense sans pôle, et le budget en fin d'année, chacun avec son écran" do
    travel_to Time.zone.local(2026, 11, 12, 12)
    @hub.revenues.find_by!(name: "Conférence Province").update!(date: Date.current - 100)
    @hub.expenses.find_by!(name: "Assurance").update!(invoice_date: Date.current - 5)
    sign_in_as @user
    post switch_hub_path(@hub)
    financio_grant!(@user)
    get URL, as: :json
    items = page["decide"].index_by { _1["key"] }
    assert_includes items.dig("late", "title"), "en retard"
    assert items.dig("late", "url").start_with?("/app/finances/treasury?")
    assert_equal "Donner un pôle à une dépense", items.dig("without_pole", "title")
    items.each_value { assert_match %r{\A/app/finances/[a-z-]+\?}, _1["url"] }
    assert_includes items.dig("without_pole", "url"), "pole=none"
    assert_includes items.dig("budget", "title"), (Date.current.year + 1).to_s
  end

  test "un exercice passé : ses douze mois, sans prévision ni « À décider » ; une année inconnue retombe sur celle-ci" do
    financio_grant!(@user)
    past = Date.current.year - 1
    @hub.revenues.create!(name: "Formation passée", amount_excl_vat_cents: 700_000, vat_rate: "0", status: "received", payment_method: "bank_transfer",
                          date: Date.new(past, 12, 20), structure: @world[:structure])
    get URL, params: { year: past }, as: :json
    assert_equal past, page["year"]
    assert_includes page["years"], past
    assert_equal 12, page.dig("months", "items").size
    assert_empty page["decide"]
    assert_nil page["time"]
    assert_match(/7.000/, page.dig("kpis", "result", "value"))
    assert_includes page["board_sheet_url"], "year=#{past}"

    get URL, params: { year: "1900" }, as: :json
    assert_equal Date.current.year, page["year"]
  end

  test "la fiche pour le CA : une page PDF, avec le droit seulement" do
    get financio_board_sheet_path
    assert_not_equal "application/pdf", response.media_type
    financio_grant!(@user)
    get financio_board_sheet_path
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_equal 1, HexaPDF::Document.new(io: StringIO.new(response.body)).pages.count
    get financio_board_sheet_path(structure_id: structures(:yggdrasil).id)
    assert_redirected_to "/app/finances?structure_id=#{structures(:yggdrasil).id}"
  end

  test "chaque détail retombe sur le chiffre affiché, et nomme ce qui le fait" do
    financio_grant!(@user)
    get URL, as: :json
    available = page.dig("kpis", "available")
    assert_equal available["value"], available.dig("calculation", "result", "value")
    assert_includes available.dig("calculation", "lines").map { _1["label"] }, "Triodos"
    assert_equal "/app/finances/treasury?structure_id=#{@world[:structure].id}", available.dig("calculation", "links", 0, "url"), "un écran déjà en v2 s'ouvre en v2"
    to_collect = page.dig("kpis", "to_collect")
    assert_equal to_collect["value"], to_collect.dig("calculation", "result", "value")
    assert_match(/Conférence Province/, to_collect.dig("calculation", "lines").map { _1["label"] }.join(" "))
    assert_equal page.dig("kpis", "result", "value"), page.dig("kpis", "result", "calculation", "result", "value")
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
    assert page.dig("poles", "rows").any?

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
