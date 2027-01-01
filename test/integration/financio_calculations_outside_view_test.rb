require "test_helper"

# « D'où vient ce chiffre ? » hors de la vue : `Financio::Calculations` construit
# chaque détail sans requête ni contexte de vue, et l'API de l'écran v2 le
# donne EXACTEMENT : mêmes titres, lignes, opérations, montants, valeurs
# formatées, notes et liens (structure reportée, traduits en v2). Jusqu'à F8,
# la comparaison se faisait avec le rendu v1 (`FinancioCalculationsHelper` dans un
# vrai contexte de vue) ; la v1 retirée, elle se fait avec le JSON que lit
# l'écran v2, construit indépendamment de ce test à partir des modèles.
# Le Reporting du Design Labs Dashboard reste en Rails : lui se compare encore
# à son contexte de vue. Personnes fictives.
class FinancioCalculationsOutsideViewTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12)
    @hub = hubs(:wallonie)
    @user = users(:two)
    build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
    @structure = Structure.default_for(@hub)
    @scope = Financio::Scope.new(hub: @hub, structure: @structure)
  end

  # Ce qu'un détail montre, à plat : deux détails égaux se rendent pareil.
  def dump(calculation)
    line = ->(l) { l && l.to_h }
    { title: calculation.title, lines: calculation.lines.map(&line), result: line.(calculation.result), note: calculation.note,
      links: calculation.links.map(&:to_h), more: calculation.more }
  end

  # Le contexte de vue d'un écran resté en Rails (le Reporting).
  def view_after(path)
    get path
    assert_response :success
    controller.view_context
  end

  def assert_same_calculations(view, poro, calls)
    assert calls.any?, "aucun détail à comparer"
    calls.each do |name, *args|
      expected = view.public_send(name, *args)
      assert_kind_of Financio::Calculation, expected, name.to_s
      assert_equal dump(expected), dump(poro.public_send(name, *args)), "#{name} diffère hors de la vue"
    end
  end

  # Tous les détails qu'une page de l'API donne à l'écran.
  def calculations_json(node)
    case node
    when Hash then (node.key?("lines") && node.key?("result") && node.key?("open_label") ? [ node ] : []) + node.values.flat_map { calculations_json(_1) }
    when Array then node.flat_map { calculations_json(_1) }
    else []
    end
  end

  # Chaque détail construit par `Financio::Calculations` à partir des modèles se
  # retrouve, à l'identique une fois sérialisé, dans ce que l'API donne à l'écran.
  def assert_api_carries(key, params, structure_param, calls)
    assert calls.any?, "aucun détail à comparer"
    get "/api/v1/my/finances/#{key}", params: params, as: :json
    assert_response :success
    shown = calculations_json(JSON.parse(response.body).fetch("finances_#{key}"))
    poro = Financio::Calculations.new(structure_param: structure_param)
    screen = Financio::Screen.new(hub: @hub, structure_id: structure_param.to_s)
    calls.each do |name, *args|
      calculation = poro.public_send(name, *args)
      assert_kind_of Financio::Calculation, calculation, name.to_s
      expected = JSON.parse(screen.calculation_json(calculation).to_json)
      assert_includes shown, expected, "#{key} : #{name} (« #{calculation.title} ») n'est pas ce que l'API donne à l'écran"
    end
  end

  test "En bref et Trésorerie : disponible, autonomie, résultat, encours et chaque case de la projection" do
    [ @structure.id, "all" ].each do |structure_param|
      scope = structure_param == "all" ? Financio::Scope.new(hub: @hub, structure: nil) : @scope
      treasury = Financio::Treasury.new(scope, freshness: Financio::Freshness.new(scope))
      overview = Financio::Overview.new(scope)
      # « Ce qu'on doit » se lit sous Trésorerie, plus sous En bref.
      assert_api_carries("overview", { structure_id: structure_param }, structure_param,
                         [ [ :available_calculation, treasury ], [ :autonomy_calculation, treasury ], [ :result_calculation, overview ],
                           [ :outstanding_calculation, treasury, :receivables ] ])
      calls = [ [ :available_calculation, treasury ], [ :outstanding_calculation, treasury, :receivables ], [ :outstanding_calculation, treasury, :payables ] ]
      treasury.projection.each_with_index do |row, i|
        # Une case vide (« – ») n'a pas de détail, sauf les deux moyennes.
        %i[start receivables habitual payables planned running end].each do |key|
          next if row.public_send(:"#{key}_cents").zero? && !%i[start end habitual running].include?(key)
          calls << [ :projection_calculation, treasury, key, row, i + 1 ]
        end
      end
      assert_api_carries("treasury", { structure_id: structure_param }, structure_param, calls)
    end
  end

  test "Recettes et dépenses : totaux, résultat, chaque catégorie et chaque personne" do
    ledger = Financio::Ledger.new(@scope, period: "ytd")
    calls = [ [ :ledger_total_calculation, ledger, :revenues ], [ :ledger_total_calculation, ledger, :expenses ], [ :ledger_result_calculation, ledger ] ]
    { revenues: ledger.revenue_lines, expenses: ledger.expense_lines }.each do |kind, lines|
      lines.select { _1.cents.positive? }.each { |line| calls << [ :category_calculation, ledger, kind, line ] }
    end
    ledger.team.select { _1.paid_cents.positive? }.each { |person| calls << [ :person_calculation, person ] }
    assert_api_carries("ledger", { period: "ytd" }, @structure.id, calls)
  end

  test "Pôles : chaque carte, chaque marche de la cascade et le résultat" do
    ledger = Financio::Ledger.new(@scope, period: "ytd")
    poles = Financio::Poles.new(@scope, range: ledger.range)
    # Les détails que l'écran montre : un pôle sans recette dit « – » (ni
    # recettes, ni contribution, ni par heure) ; sans dépense directe ni
    # heure, pas de détail non plus.
    calls = poles.cards.flat_map do |card|
      linked = card.revenues_cents.positive?
      [ ([ :pole_revenues_calculation, poles, card, ledger.period ] if linked),
        ([ :pole_expenses_calculation, poles, card, ledger.period ] if card.direct_expenses_cents.positive?),
        ([ :pole_contribution_calculation, card ] if linked), ([ :pole_per_hour_calculation, card ] if linked && card.hours.positive?) ].compact
    end
    poles.steps.each { |step| calls << [ :market_calculation, poles, step, ledger.period ] }
    calls << [ :poles_result_calculation, poles ]
    assert_api_carries("poles", { period: "ytd" }, @structure.id, calls)
  end

  test "Coûts et budget, kilomètres : formations, m², coût des déplacements" do
    unit_costs = Financio::UnitCosts.new(@scope)
    rate = Financio::Settings.reference_hourly_rate_cents(@hub)
    calls = unit_costs.trainings.flat_map { |training| %i[revenues expenses margin].map { [ :training_calculation, training, _1 ] } }
    unit_costs.designs_with_area.each { |design| calls << [ :m2_calculation, design, rate ] }
    assert_api_carries("unit_costs", {}, @structure.id, calls)
    assert_api_carries("mileage", {}, @structure.id,
                       [ [ :km_cost_calculation, Financio::Mileage.new(@scope, range: Financio::Ledger.new(@scope, period: nil).range) ] ])
  end

  test "Design Lab, hors de la lentille : sans structure, les mêmes détails" do
    view = view_after(conceptio_reporting_path)
    poro = Financio::Calculations.new
    portfolio = Financio::DesignPortfolio.new(@scope)
    rows = portfolio.with_revenue_rows
    totals = portfolio.totals(rows)
    calls = [ [ :dl_collected_calculation, rows, totals ], [ :dl_hours_calculation, totals ] ]
    rows.each { |row| calls << [ :dl_balance_calculation, row ] << [ :dl_per_hour_calculation, row ] }
    assert_same_calculations(view, poro, calls)
  end

  test "aucun détail ne dépend de la requête : construit sans requête ouverte, il nomme ses liens" do
    calculation = Financio::Calculations.new(structure_param: "all").available_calculation(Financio::Treasury.new(@scope, freshness: Financio::Freshness.new(@scope)))
    assert_equal [ "/financio/treasury?structure_id=all" ], calculation.links.map(&:href)
    assert calculation.lines.any?
  end
end

# Garde « sortie d'or » (relecture de #169) : le test ci-dessus compare l'API
# et l'objet, qui partagent le même code. Celui-ci compare au rendu v1 D'AVANT
# le refactor (main ad75e60ad), capturé à date fixe sur le même décor : le
# titre et le résultat de chaque détail, écran par écran. Depuis F8, ce qui le
# porte est ce que l'API donne à l'écran v2 (le Reporting reste en Rails). Un
# écart légitime (un libellé revu, le décor enrichi) se recapture en conscience.
class FinancioCalculationsExtractionTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  # Le nom de la capture, la clé de l'API et ses paramètres. « ledger_year »
  # était la période « year » de la v1, qui retombait sur l'année à date.
  SCREENS = { "home" => [ "overview" ], "treasury" => [ "treasury" ], "ledger_year" => [ "ledger", { period: "ytd" } ],
              "poles" => [ "poles" ], "mileage" => [ "mileage" ], "unit_costs" => [ "unit_costs" ] }.freeze

  setup do
    travel_to Time.zone.local(2026, 11, 18, 10, 0, 0)
    @hub = hubs(:wallonie)
    @user = users(:two)
    build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def calculations_json(node)
    case node
    when Hash then (node.key?("lines") && node.key?("result") && node.key?("open_label") ? [ node ] : []) + node.values.flat_map { calculations_json(_1) }
    when Array then node.flat_map { calculations_json(_1) }
    else []
    end
  end

  test "chaque détail donne toujours ce que rendait la v1 avant le refactor" do
    golden = YAML.load_file(file_fixture("financio_calculs_golden.yml"))
    SCREENS.each do |name, (key, params)|
      get "/api/v1/my/finances/#{key}", params: params || {}, as: :json
      assert_response :success
      shown = calculations_json(JSON.parse(response.body).fetch("finances_#{key}")).map do |c|
        result = c["result"]&.values_at("op", "label", "value")&.compact&.join(" ")
        "#{c["title"].squish} => #{result&.squish}"
      end
      assert_equal golden.fetch(name).sort, shown.sort, "#{name} : le détail a changé depuis le refactor"
    end
  end

  test "le Reporting du Design Labs Dashboard rend toujours ce qu'il rendait avant le refactor" do
    golden = YAML.load_file(file_fixture("financio_calculs_golden.yml"))
    get conceptio_reporting_path
    assert_response :success
    shown = css_select("[data-testid=financio-calcul-panel]").map do |panel|
      "#{panel.at_css("p").text.squish} => #{panel.at_css("[data-testid=financio-calcul-result]")&.text&.squish}"
    end
    assert_equal golden.fetch("reporting"), shown
  end
end
