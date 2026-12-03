require "test_helper"

# « D'où vient ce chiffre ? » hors de la vue : `Financio::Calculs` construit
# chaque détail sans requête ni contexte de vue (ce que fera l'API de l'écran
# v2), et ce qu'il construit est EXACTEMENT ce que la v1 rend par
# `FinancioCalculsHelper` dans un vrai contexte de vue : mêmes titres, lignes,
# opérations, montants, valeurs formatées, notes et liens (structure reportée).
# Personnes fictives.
class FinancioCalculsHorsVueTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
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
  def dump(calcul)
    line = ->(l) { l && l.to_h }
    { title: calcul.title, lines: calcul.lines.map(&line), result: line.(calcul.result), note: calcul.note,
      links: calcul.links.map(&:to_h), more: calcul.more }
  end

  # Le contexte de vue de l'écran v1 que l'on vient d'ouvrir (avec sa structure).
  def view_after(path)
    get path
    assert_response :success
    controller.view_context
  end

  def assert_same_calculs(view, poro, calls)
    assert calls.any?, "aucun détail à comparer"
    calls.each do |name, *args|
      expected = view.public_send(name, *args)
      assert_kind_of Financio::Calcul, expected, name.to_s
      assert_equal dump(expected), dump(poro.public_send(name, *args)), "#{name} diffère hors de la vue"
    end
  end

  test "En bref et Trésorerie : disponible, autonomie, résultat, encours et chaque case de la projection" do
    [ @structure.id, "all" ].each do |structure_param|
      view = view_after(financio_treasury_path(structure_id: structure_param))
      poro = Financio::Calculs.new(structure_param: structure_param)
      treasury = Financio::Treasury.new(@scope, freshness: Financio::Freshness.new(@scope))
      overview = Financio::Overview.new(@scope)
      calls = [ [ :calcul_disponible, treasury ], [ :calcul_autonomie, treasury ], [ :calcul_resultat, overview ],
                [ :calcul_encours, treasury, :receivables ], [ :calcul_encours, treasury, :payables ] ]
      treasury.projection.each_with_index do |row, i|
        %i[start receivables habitual payables planned running end].each { |key| calls << [ :calcul_projection, treasury, key, row, i + 1 ] }
      end
      assert_same_calculs(view, poro, calls)
    end
  end

  test "Recettes et dépenses : totaux, résultat, chaque catégorie et chaque personne" do
    view = view_after(financio_ledger_path(period: "year"))
    poro = Financio::Calculs.new(structure_param: @structure.id)
    ledger = Financio::Ledger.new(@scope, period: "year")
    calls = [ [ :calcul_total_ledger, ledger, :revenues ], [ :calcul_total_ledger, ledger, :expenses ], [ :calcul_resultat_ledger, ledger ] ]
    { revenues: ledger.revenue_lines, expenses: ledger.expense_lines }.each do |kind, lines|
      lines.select { _1.cents.positive? }.each { |line| calls << [ :calcul_categorie, ledger, kind, line ] }
    end
    ledger.team.select { _1.paid_cents.positive? }.each { |person| calls << [ :calcul_personne, person ] }
    assert_same_calculs(view, poro, calls)
  end

  test "Pôles : chaque carte, chaque marche de la cascade et le résultat" do
    view = view_after(financio_poles_path(period: "year"))
    poro = Financio::Calculs.new(structure_param: @structure.id)
    ledger = Financio::Ledger.new(@scope, period: "year")
    poles = Financio::Poles.new(@scope, range: ledger.range)
    calls = poles.cards.flat_map do |card|
      [ [ :calcul_pole_recettes, poles, card, ledger.period ], [ :calcul_pole_depenses, poles, card, ledger.period ],
        [ :calcul_pole_contribution, card ], [ :calcul_pole_par_heure, card ] ]
    end
    poles.steps.each { |step| calls << [ :calcul_marche, poles, step, ledger.period ] }
    calls << [ :calcul_resultat_poles, poles ]
    assert_same_calculs(view, poro, calls)
  end

  test "Coûts et budget, kilomètres : formations, m², coût des déplacements" do
    view = view_after(financio_unit_costs_path)
    poro = Financio::Calculs.new(structure_param: @structure.id)
    unit_costs = Financio::UnitCosts.new(@scope)
    rate = Financio::Settings.reference_hourly_rate_cents(@hub)
    calls = unit_costs.trainings.flat_map { |training| %i[revenues expenses margin].map { [ :calcul_formation, training, _1 ] } }
    unit_costs.designs_with_area.each { |design| calls << [ :calcul_m2, design, rate ] << [ :calcul_m2, design, nil ] }
    calls << [ :calcul_km_cout, Financio::Mileage.new(@scope, range: Financio::Ledger.new(@scope, period: nil).range) ]
    assert_same_calculs(view, poro, calls)
  end

  test "Design Lab, hors de la lentille : sans structure, les mêmes détails" do
    view = view_after(conceptio_reporting_path)
    poro = Financio::Calculs.new
    portfolio = Financio::DesignPortfolio.new(@scope)
    rows = portfolio.with_revenue_rows
    totals = portfolio.totals(rows)
    calls = [ [ :calcul_dl_encaisse, rows, totals ], [ :calcul_dl_heures, totals ] ]
    rows.each { |row| calls << [ :calcul_dl_solde, row ] << [ :calcul_dl_par_heure, row ] }
    assert_same_calculs(view, poro, calls)
  end

  test "aucun détail ne dépend de la requête : construit sans requête ouverte, il nomme ses liens" do
    calcul = Financio::Calculs.new(structure_param: "all").calcul_disponible(Financio::Treasury.new(@scope, freshness: Financio::Freshness.new(@scope)))
    assert_equal [ "/financio/treasury?structure_id=all" ], calcul.links.map(&:href)
    assert calcul.lines.any?
  end
end

# Garde « sortie d'or » (relecture de #169) : le test ci-dessus compare la vue
# et l'objet, qui partagent désormais le même code. Celui-ci compare au rendu
# v1 D'AVANT le refactor (main ad75e60ad), capturé à date fixe sur le même
# décor : le titre et le résultat de chaque détail, écran par écran. Un écart
# légitime (un libellé revu, le décor enrichi) se recapture en conscience.
class FinancioCalculsSortieDOrTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  SCREENS = { "home" => :financio_root_path, "treasury" => :financio_treasury_path, "ledger_year" => [ :financio_ledger_path, { period: "year" } ],
              "poles" => :financio_poles_path, "mileage" => :financio_mileage_path, "unit_costs" => :financio_unit_costs_path,
              "reporting" => :conceptio_reporting_path }.freeze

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

  test "chaque détail rend toujours ce que rendait la v1 avant le refactor" do
    golden = YAML.load_file(file_fixture("financio_calculs_golden.yml"))
    SCREENS.each do |name, (helper, params)|
      get public_send(helper, **(params || {}))
      assert_response :success
      shown = css_select("[data-testid=financio-calcul-panel]").map do |panel|
        "#{panel.at_css("p").text.squish} => #{panel.at_css("[data-testid=financio-calcul-result]")&.text&.squish}"
      end
      assert_equal golden.fetch(name), shown, "#{name} : le détail a changé depuis le refactor"
    end
  end
end
