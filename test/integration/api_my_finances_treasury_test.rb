require "test_helper"

# v2 (F2) : « Trésorerie » de la lentille Finances par l'API de l'écran
# (`/api/v1/my/finances/treasury`) et ce que propose « Signaler une dépense
# prévue » (`/api/v1/my/finances/planned_expense_form`). Même garde que la v1
# (le droit `financio` dans ce hub), mêmes chiffres, chaque case de la
# projection avec son détail. Personnes fictives.
class ApiMyFinancesTreasuryTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  URL = "/api/v1/my/finances/treasury".freeze
  FORM = "/api/v1/my/finances/planned_expense_form".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def page = json["finances_treasury"]

  test "sans le droit financio : 403 sur l'écran comme sur le formulaire" do
    [ URL, FORM ].each do |url|
      get url, as: :json
      assert_response :forbidden
      assert_equal "insufficient_scope", json.dig("error", "code")
    end
  end

  test "les comptes, la projection, les encours et les dépenses prévues" do
    financio_grant!(@user)
    get URL, as: :json
    assert_response :success
    assert_equal "treasury", page["frame"]["nav"].find { _1["current"] }["key"]
    assert_equal I18n.t("financio.treasury.show.title"), page["title"]

    accounts = page["accounts"]
    assert_equal [ "Triodos" ], accounts["items"].map { _1["name"] }
    assert_nil accounts["items"].first["structure"], "une seule structure choisie : pas de nom de structure"
    assert_equal accounts["total"], accounts.dig("calcul", "result", "value")

    projection = page["projection"]
    assert_equal 3, projection["months"].size
    assert_equal %w[start receivables habitual payables planned running end], projection["rows"].map { _1["key"] }
    planned_row = projection["rows"].find { _1["key"] == "planned" }
    assert planned_row["cells"].first["value"].start_with?("− "), "une sortie se lit « − »"
    assert_equal "minus", planned_row["cells"].first["tone"]
    assert_match(/Stand au salon/, planned_row.dig("cells", 0, "calcul", "lines").map { _1["label"] }.join(" "))
    planned_row["cells"].drop(1).each do |cell|
      assert_equal "–", cell["value"]
      assert_nil cell["calcul"], "une case vide n'a pas de détail"
    end
    habitual = projection["rows"].find { _1["key"] == "habitual" }
    assert habitual["cells"].all? { _1["calcul"] }, "une moyenne s'explique toujours"
    finish = projection["rows"].find { _1["key"] == "end" }
    assert finish["strong"]
    assert_equal finish.dig("cells", 0, "value"), finish.dig("cells", 0, "calcul", "result", "value")
    assert_equal 3, projection.dig("threshold", "cells").size

    assert_equal [ "Conférence Province" ], page.dig("receivables", "items").map { _1["name"] }
    assert_match(/jours de retard/, page.dig("receivables", "items", 0, "late"))
    assert_equal [ "Assurance" ], page.dig("payables", "items").map { _1["name"] }
    assert_nil page.dig("payables", "more")
    assert_equal page.dig("payables", "total"), page.dig("payables", "calcul", "result", "value")

    assert_equal [ "Stand au salon" ], page.dig("planned", "items").map { _1["name"] }
    assert_equal false, page.dig("planned", "items", 0, "mine"), "personne ne l'a signalée : personne ne la retire"
  end

  # La v1 est retirée (F8) : la garantie « mêmes chiffres » se tient contre le
  # modèle que lisait son écran.
  test "les mêmes chiffres que le modèle de la v1" do
    financio_grant!(@user)
    scope = Financio::Scope.new(hub: @hub, structure: Structure.default_for(@hub))
    treasury = Financio::Treasury.new(scope, freshness: Financio::Freshness.new(scope))
    get URL, as: :json
    assert_equal treasury.projection.map { ApplicationController.helpers.eur(_1.end_cents) }, page["projection"]["rows"].last["cells"].map { _1["value"] }
    assert_equal ApplicationController.helpers.eur(treasury.available_cents), page.dig("accounts", "total")
  end

  test "« mine » : la dépense que j'ai signalée, tant qu'elle est prévue" do
    financio_grant!(@user)
    @world[:planned].update!(requested_by: @user)
    get URL, as: :json
    assert page.dig("planned", "items", 0, "mine")
    assert_match(/signalée par/, page.dig("planned", "items", 0, "by"))
  end

  test "toutes les structures : chaque compte dit la sienne" do
    financio_grant!(@user)
    get URL, params: { structure_id: "all" }, as: :json
    assert_equal @world[:structure].name, page.dig("accounts", "items", 0, "structure")
  end

  test "une structure vide : le cadre et l'explication, aucun zéro" do
    financio_grant!(@user)
    get URL, params: { structure_id: structures(:yggdrasil).id }, as: :json
    assert page.dig("frame", "empty")
    assert_nil page["accounts"]
    assert_nil page["projection"]
  end

  test "le formulaire : libellés v1, pôles actifs, structures, catégories de dépense" do
    financio_grant!(@user)
    @hub.finance_categories.create!(label: "Matériel", kind: "expense", enabled: true, position: 99)
    @hub.finance_categories.create!(label: "Ventes", kind: "revenue", enabled: true, position: 100)
    get FORM, as: :json
    assert_response :success
    form = json["finances_planned_expense_form"]
    assert_equal I18n.t("financio.planned_expenses.new.title"), form.dig("labels", "title")
    assert_equal @world[:structure].id.to_s, form["default_structure_id"]
    assert_equal Date.current.iso8601, form["min_date"]
    assert_includes form["poles"].map { _1["label"] }, "Design Lab"
    assert_includes form["categories"], "Matériel"
    assert_not_includes form["categories"], "Ventes"
    assert_includes form["structures"].map { _1["id"] }, structures(:yggdrasil).id.to_s
  end

  test "signaler puis retirer par l'écran : la dépense entre dans la projection, puis en sort" do
    financio_grant!(@user)
    post "/api/v1/financio/planned_expenses", params: { name: "Grelinette", amount_excl_vat_euros: "1 234,50",
                                                        payment_date: Date.current.next_month.beginning_of_month + 3,
                                                        structure_id: @world[:structure].id, pole_id: @world[:design].id }, headers: ORIGIN, as: :json
    assert_response :created
    id = json.dig("expense", "id")
    get URL, as: :json
    mine = page.dig("planned", "items").find { _1["name"] == "Grelinette" }
    assert mine["mine"]
    assert_equal "1 235 €", mine["amount"].gsub(/[[:space:]]/, " "), "arrondi à l'euro, comme la v1"
    delete "/api/v1/financio/planned_expenses/#{id}", headers: ORIGIN, as: :json
    assert_response :no_content
    get URL, as: :json
    assert_not page.dig("planned", "items").any? { _1["name"] == "Grelinette" }
  end
end
