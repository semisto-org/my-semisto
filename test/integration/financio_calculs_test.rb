require "test_helper"

# « D'où vient ce chiffre ? » (CA du 2026-10-26) — chaque montant calculé de
# la lentille Finances se survole et se clique pour voir son calcul. Ce qu'on
# vérifie ici : le détail est là, il nomme les pièces qui font le chiffre, et
# son résultat RETOMBE sur le chiffre affiché — un détail qui donnerait un
# autre total que l'écran serait pire que pas de détail.
class FinancioCalculsTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "chaque écran à montants calculés porte des détails, avec leur bulle et leur panneau" do
    %i[financio_root_path financio_treasury_path financio_ledger_path financio_poles_path
       conceptio_reporting_path financio_unit_costs_path financio_mileage_path].each do |screen|
      get public_send(screen)
      assert_response :success
      assert_select "[data-testid=financio-calcul][data-controller~=financio-calcul] > details[data-controller~=popover]", { minimum: 1 }, "#{screen} : aucun détail"
      assert_select "[data-testid=financio-calcul] > details > summary + [data-testid=financio-calcul-panel]", { minimum: 1 },
                    "#{screen} : le panneau doit suivre le résumé (le contrôleur popover recadre le premier panneau)"
      assert_select "[data-testid=financio-calcul] > details + [data-testid=financio-calcul-bulle][hidden]", { minimum: 1 }, screen.to_s
    end
  end

  test "En bref : le disponible se détaille compte par compte et retombe sur le chiffre" do
    get financio_root_path
    kpi = css_select("[data-testid=kpi-available]").first
    shown = kpi.at_css("summary").text.strip
    panel = kpi.at_css("[data-testid=financio-calcul-panel]")
    assert_includes panel.text, "Triodos"
    assert panel.at_css("[data-testid=financio-calcul-result]").text.strip.end_with?(shown), "le détail doit retomber sur #{shown}"
  end

  test "En bref : ce qu'on nous doit nomme la facture en retard" do
    get financio_root_path
    assert_select "[data-testid=kpi-outstanding] [data-testid=financio-calcul-panel]", text: /Conférence Province/
  end

  test "Trésorerie : les charges courantes montrent les six mois qui font la moyenne, et disent ce qu'elles contiennent" do
    get financio_treasury_path
    cell = css_select("[data-testid=financio-projection-running]").first
    panel = cell.at_css("[data-testid=financio-calcul-panel]")
    assert panel, "la case des charges courantes doit se détailler"
    assert_match(/÷ 6 mois/, panel.text)
    assert_match(/freelances/, panel.text)
    shown = cell.at_css("summary").text.delete("−").strip
    assert panel.at_css("[data-testid=financio-calcul-result]").text.strip.end_with?(shown), "le détail doit retomber sur #{shown}"
  end

  test "Trésorerie : la dépense prévue est nommée dans le mois où elle tombe" do
    get financio_treasury_path
    assert_select "[data-testid=financio-projection-planned] [data-testid=financio-calcul-panel]", text: /Stand au salon/
  end

  test "Recettes et dépenses : une catégorie se détaille en pièces, avec le lien vers ces pièces" do
    get financio_ledger_path(period: "rolling")
    assert_select "[data-testid=financio-lines-expenses] [data-testid=financio-calcul-panel]", text: /Salle du week-end/
    assert_select "[data-testid=financio-lines-expenses] [data-testid=financio-calcul-link][href*='category=H']"
  end

  test "Pôles : les dépenses directes nomment leurs pièces, et la liste filtrée par pôle les retrouve" do
    get financio_poles_path(period: "rolling")
    assert_select "[data-testid=financio-pole-card] [data-testid=financio-calcul-panel]", text: /Salle du week-end/

    get financio_pieces_path(kind: "expenses", period: "rolling", pole: @world[:academy].id)
    assert_select "[data-testid=financio-pieces-pole]", text: /Academy/
    assert_select "[data-testid=financio-piece]", count: 1
    assert_select "[data-testid=financio-pieces]", text: /Salle du week-end/
  end

  test "Pôles : une dépense partagée entre deux pôles compte pour sa moitié, et le dit" do
    @world[:paid].update!(pole_ids: [ @world[:academy].id, @world[:design].id ])
    get financio_poles_path(period: "rolling")
    assert_select "[data-testid=financio-calcul-panel]", text: /partagée entre 2 pôles/
  end

  test "Design Lab : le montant par heure se détaille et mène au reporting du projet" do
    get conceptio_reporting_path
    panels = css_select("[data-testid=financio-dl-row] [data-testid=financio-calcul-panel]")
    assert panels.any? { _1.text.include?("Offre acceptée") }
    assert_select "[data-testid=financio-dl-row] [data-testid=financio-calcul-link][href=?]", project_reporting_path(@world[:project])
  end

  test "Coûts : sans taux de référence, le coût au m² dit que les heures ne comptent pas, et le projet est cliquable" do
    get financio_unit_costs_path
    assert_select "[data-testid=financio-design-m2-row] a[href=?]", project_reporting_path(@world[:project])
    assert_select "[data-testid=financio-design-m2-row] [data-testid=financio-calcul-panel]", text: /non valorisées/
  end
end
