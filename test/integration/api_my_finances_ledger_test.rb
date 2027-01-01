require "test_helper"

# v2 (F3) : « Recettes et dépenses » et « Les pièces » de la lentille Finances
# par l'API de l'écran (`/api/v1/my/finances/ledger`, `/pieces`). Même garde que
# la v1 (le droit `financio` dans ce hub), mêmes chiffres, mêmes filtres.
# Personnes fictives.
class ApiMyFinancesLedgerTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  LEDGER = "/api/v1/my/finances/ledger".freeze
  RECORDS = "/api/v1/my/finances/records".freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # le décor se pose autour d'aujourd'hui : tout doit tenir dans une année
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  test "sans le droit financio : 403 sur les deux écrans" do
    [ LEDGER, RECORDS ].each do |url|
      get url, as: :json
      assert_response :forbidden
      assert_equal "insufficient_scope", json.dig("error", "code")
    end
  end

  test "les totaux, « pour 100 € », les catégories et l'équipe, chaque montant avec son détail" do
    financio_grant!(@user)
    get LEDGER, params: { period: "year_that_does_not_exist" }, as: :json
    assert_response :success
    page = json["finances_ledger"]
    assert_equal [ "ytd" ], page.dig("periods", "items").select { _1["current"] }.map { _1["key"] }, "une période inconnue se lit « à date »"
    assert_equal %w[revenues expenses result], page["totals"].map { _1["key"] }
    page["totals"].each { |total| assert_equal total["value"], total.dig("calculation", "result", "value"), total["key"] }
    page["hundred"].each { |h| assert_equal 100, h["parts"].sum { _1["share"] }, h["key"] if h["parts"].any? }
    expenses = page["lines"].find { _1["key"] == "expenses" }
    plants = expenses["items"].find { _1["label"] == "Plants" }
    assert_equal "/app/finances/records?category=Plants&kind=expenses&period=ytd&structure_id=#{@world[:structure].id}", plants["url"]
    assert plants["calculation"]
    assert_includes page.dig("team", "columns").keys, "semos"
  end

  # La v1 est retirée (F8) : la garantie « mêmes chiffres » se tient contre le
  # modèle que lisait son écran.
  test "les mêmes totaux que le modèle de la v1" do
    financio_grant!(@user)
    ledger = Financio::Ledger.new(Financio::Scope.new(hub: @hub, structure: Structure.default_for(@hub)))
    get LEDGER, as: :json
    totals = json.dig("finances_ledger", "totals")
    assert_equal ApplicationController.helpers.eur(ledger.revenues_cents), totals[0]["value"]
    assert_equal ApplicationController.helpers.eur(ledger.expenses_cents), totals[1]["value"]
  end

  test "les pièces : sorte, catégorie, pôle, sans pôle, et le justificatif manquant" do
    financio_grant!(@user)
    get RECORDS, params: { kind: "expenses", period: "rolling" }, as: :json
    page = json["finances_records"]
    names = page["records"].map { _1["name"] }
    assert_includes names, "Plants"
    assert_equal "Manquant", page["records"].first["missing"]
    assert_nil page["records"].first["document"]
    assert_includes page.dig("filters", "category", "options").map { _1["value"] }, "Plants"
    assert_equal "Fournisseur", page.dig("columns", "who")

    get RECORDS, params: { kind: "expenses", period: "rolling", category: "Plants" }, as: :json
    assert_equal [ "Plants" ], json["finances_records"]["records"].map { _1["name"] }
    assert_equal "Plants", json.dig("finances_records", "filters", "category", "current")

    get RECORDS, params: { kind: "expenses", period: "rolling", pole: @world[:design].id }, as: :json
    assert_equal [ "Plants" ], json["finances_records"]["records"].map { _1["name"] }

    [ { pole: "none" }, { common: "1" } ].each do |filter|
      get RECORDS, params: { kind: "expenses", period: "rolling" }.merge(filter), as: :json
      common = json["finances_records"]["records"].map { _1["name"] }
      assert_includes common, "Assurance", filter.inspect
      assert_not_includes common, "Plants", filter.inspect
      assert_equal "none", json.dig("finances_records", "filters", "pole", "current")
    end

    get RECORDS, params: { kind: "revenues", period: "rolling" }, as: :json
    page = json["finances_records"]
    assert_equal "Client", page.dig("columns", "who")
    assert_includes page["records"].map { _1["name"] }, "Acompte Chapelle"
    assert_equal [ "revenues" ], page["kinds"].select { _1["current"] }.map { _1["key"] }
  end

  test "la pagination : 30 par page, une page hors bornes revient dans les bornes" do
    financio_grant!(@user)
    31.times { |i| @hub.expenses.create!(name: "Petite dépense #{i}", amount_excl_vat_cents: 100, vat_rate: "0", status: "paid", invoice_date: Date.current - 3, structure: @world[:structure]) }
    get RECORDS, params: { kind: "expenses", period: "rolling", page: 99 }, as: :json
    page = json["finances_records"]
    assert_equal 2, page.dig("pagination", "page")
    assert_equal 2, page.dig("pagination", "pages")
    assert_operator page["records"].size, :<, 30
  end

  test "un pôle d'un autre hub ne filtre rien" do
    financio_grant!(@user)
    other = Hub.where.not(id: @hub.id).first.poles.create!(label: "Ailleurs", canonical_key: "elsewhere_#{SecureRandom.hex(2)}", enabled: true, position: 0)
    get RECORDS, params: { kind: "expenses", period: "rolling", pole: other.id }, as: :json
    assert_includes json["finances_records"]["records"].map { _1["name"] }, "Assurance"
    assert_equal "", json.dig("finances_records", "filters", "pole", "current")
  end

  test "des filtres qui ne sont pas des chaînes ne filtrent rien et ne lèvent pas" do
    financio_grant!(@user)
    get "#{RECORDS}?kind=expenses&period=rolling&category[a]=1", headers: { "Accept" => "application/json" }
    assert_response :success
    assert_equal "", json.dig("finances_records", "filters", "category", "current")
    assert_includes json["finances_records"]["records"].map { _1["name"] }, "Assurance"

    get "#{RECORDS}?kind=expenses&period=rolling&page[]=2&pole[x]=1", headers: { "Accept" => "application/json" }
    assert_response :success
    assert_equal 1, json.dig("finances_records", "pagination", "page")
    assert_equal "", json.dig("finances_records", "filters", "pole", "current")
  end
end
