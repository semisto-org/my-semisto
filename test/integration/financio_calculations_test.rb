require "test_helper"

# « D'où vient ce chiffre ? » (CA du 2026-10-26) — chaque montant calculé de
# la lentille Finances se survole et se clique pour voir son calcul. Ce qu'on
# vérifie ici : le détail est là, il nomme les pièces qui font le chiffre, et
# son résultat RETOMBE sur le chiffre affiché — un détail qui donnerait un
# autre total que l'écran serait pire que pas de détail.
#
# F8 : les écrans de la lentille sont en v2 ; le détail voyage dans l'API de
# l'écran (`calculation`), et c'est là qu'on le lit. Le Reporting du Design Labs
# Dashboard reste en Rails, avec sa bulle et son panneau.
class FinancioCalculationsTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # le décor se pose autour d'aujourd'hui : tout doit tenir dans une année
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def finances(key, **params)
    get "/api/v1/my/finances/#{key == "pieces" ? "records" : key}", params: params, as: :json
    assert_response :success
    JSON.parse(response.body).fetch("finances_#{key == "pieces" ? "records" : key}")
  end

  # Tous les détails d'une page : chaque objet qui a un titre, des lignes et un résultat.
  def calculations(node)
    case node
    when Hash then (node.key?("lines") && node.key?("result") && node.key?("open_label") ? [ node ] : []) + node.values.flat_map { calculations(_1) }
    when Array then node.flat_map { calculations(_1) }
    else []
    end
  end

  test "chaque écran à montants calculés porte des détails, chacun avec son résultat" do
    %w[overview treasury ledger poles unit_costs mileage].each do |key|
      found = calculations(finances(key))
      assert found.any?, "#{key} : aucun détail"
      assert found.all? { _1.dig("result", "value").present? }, "#{key} : un détail sans résultat"
    end
  end

  test "le Reporting du Design Labs Dashboard garde sa bulle et son panneau" do
    get conceptio_reporting_path
    assert_select "[data-testid=financio-calcul][data-controller~=financio-calculation] > details[data-controller~=popover]", minimum: 1
    assert_select "[data-testid=financio-calcul] > details > summary + [data-testid=financio-calcul-panel]", { minimum: 1 },
                  "le panneau doit suivre le résumé (le contrôleur popover recadre le premier panneau)"
    assert_select "[data-testid=financio-calcul] > details + [data-testid=financio-calcul-bulle][hidden]", minimum: 1
  end

  test "En bref : le disponible se détaille compte par compte et retombe sur le chiffre" do
    kpi = finances("overview").dig("kpis", "available")
    assert_includes kpi["calculation"]["lines"].map { _1["label"] }.join(" "), "Triodos"
    assert kpi.dig("calculation", "result", "value").end_with?(kpi["value"]), "le détail doit retomber sur #{kpi["value"]}"
  end

  test "En bref : ce qu'on nous doit nomme la facture en retard" do
    assert_match(/Conférence Province/, calculations(finances("overview").dig("kpis", "to_collect")).to_json)
  end

  test "Trésorerie : les charges courantes montrent les six mois qui font la moyenne, et disent ce qu'elles contiennent" do
    cell = finances("treasury").dig("projection", "rows").find { _1["key"] == "running" }["cells"].first
    assert cell["calculation"], "la case des charges courantes doit se détailler"
    text = cell["calculation"].to_json
    assert_match(/÷ 6 mois/, text)
    assert_match(/freelances/, text)
    shown = cell["value"].delete("−").strip
    assert cell.dig("calculation", "result", "value").end_with?(shown), "le détail doit retomber sur #{shown}"
  end

  test "Trésorerie : la dépense prévue est nommée dans le mois où elle tombe" do
    planned = finances("treasury").dig("projection", "rows").find { _1["key"] == "planned" }
    assert_match(/Stand au salon/, planned["cells"].first["calculation"].to_json)
  end

  test "Recettes et dépenses : une catégorie se détaille en pièces, avec le lien vers ces pièces" do
    expenses = finances("ledger", period: "rolling")["lines"].find { _1["key"] == "expenses" }
    found = calculations(expenses)
    assert_match(/Salle du week-end/, found.to_json)
    assert found.flat_map { _1["links"] }.any? { _1["url"].include?("category=H") }
  end

  test "Pôles : les dépenses directes nomment leurs pièces, et la liste filtrée par pôle les retrouve" do
    assert_match(/Salle du week-end/, calculations(finances("poles", period: "rolling")["cards"]).to_json)

    page = finances("pieces", kind: "expenses", period: "rolling", pole: @world[:academy].id.to_s)
    assert_equal @world[:academy].id.to_s, page.dig("filters", "pole", "current")
    assert_equal [ "Salle du week-end" ], page["records"].map { _1["name"] }
  end

  test "Pôles : une dépense partagée entre deux pôles compte pour sa moitié, et le dit" do
    @world[:paid].update!(pole_ids: [ @world[:academy].id, @world[:design].id ])
    assert_match(/partagée entre 2 pôles/, calculations(finances("poles", period: "rolling")).to_json)
  end

  test "Design Lab : le montant par heure se détaille et mène au reporting du projet" do
    get conceptio_reporting_path
    panels = css_select("[data-testid=financio-dl-row] [data-testid=financio-calcul-panel]")
    assert panels.any? { _1.text.include?("Offre acceptée") }
    assert_select "[data-testid=financio-dl-row] [data-testid=financio-calcul-link][href=?]", project_reporting_path(@world[:project])
  end

  test "Coûts : sans taux de référence, le coût au m² dit que les heures ne comptent pas, et le projet est cliquable" do
    row = finances("unit_costs").dig("designs", "rows").find { _1["id"] == @world[:project].id }
    assert_equal project_reporting_path(@world[:project]), row["url"]
    assert_match(/non valorisées/, row.dig("per_m2", "calculation").to_json)
  end
end
