require "test_helper"

# 2026-10-28 (Michael) — la barre et la recherche simplifiées : « Outils
# d'équipe » range les Sondages ; le panneau de recherche ne porte plus de
# raccourcis ; Rapports et La totale passent dans le menu du compte de la My
# Bar, réservés aux comptes de `User::PREVIEW_EMAILS`.
class TeamToolsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "« Outils d'équipe » mène aux Sondages, sa sous-page" do
    get team_tools_path
    assert_response :success
    assert_equal "/team-tools", team_tools_path
    assert_select "h1", text: "Outils d'équipe"
    assert_select "[data-testid=team-tools] a[data-testid=team-tool-polls][href=?]", "/app/outils/sondages"
  end

  # 2026-12 — les écrans des Sondages sont en React : les adresses v1 y mènent.
  test "les adresses v1 des sondages mènent à l'écran React" do
    get "/team-tools/polls"
    assert_redirected_to "/app/outils/sondages"
    get "/team-tools/polls/new"
    assert_redirected_to "/app/outils/sondages/nouveau"
    get "/team-tools/polls/new?kind=questions"
    assert_redirected_to "/app/outils/sondages/nouveau?sorte=questions"
    get "/team-tools/polls/42"
    assert_redirected_to "/app/outils/sondages/42"
    get "/team-tools/polls/42/edit"
    assert_redirected_to "/app/outils/sondages/42/modifier"
  end

  test "les sondages ouverts se comptent sur la tuile" do
    @hub.polls.create!(kind: "questions", title: "Ton avis", created_by: @user, status: "open")
    get team_tools_path
    assert_select "[data-testid=team-tool-polls-open]", text: /1 ouvert/
  end

  test "les anciennes adresses de l'Academy mènent aux Sondages" do
    get "/academio/sondages"
    assert_redirected_to "/team-tools/polls"
    get "/academio/sondages/42"
    assert_redirected_to "/team-tools/polls/42"
  end

  test "les anciennes adresses /polls mènent sous /team-tools" do
    get "/polls"
    assert_redirected_to "/team-tools/polls"
    get "/polls/42/edit"
    assert_redirected_to "/team-tools/polls/42/edit"
  end

  test "le panneau de recherche n'a plus de raccourcis" do
    get activity_path
    assert_select "[data-testid=jump-menu-panel]" do
      # « Voir tout → » sous la liste des projets reste : ce n'est pas une tuile.
      [ activity_path, calendar_path, reports_path, everything_path ].each do |chemin|
        assert_select "a[href=?]", chemin, 0
      end
    end
  end

  test "le panneau de recherche du cadre s'ouvre au centre, comme Spotlight" do
    get activity_path
    panneau = css_select("[data-testid=cadre] [data-testid=jump-menu-panel]").first
    assert panneau, "le cadre porte son panneau de recherche"
    assert_includes panneau["class"], "left-1/2"
    assert_includes panneau["class"], "-translate-x-1/2"
  end

  test "Rapports et La totale ne sont pas dans le menu du compte des autres" do
    get activity_path
    assert_select "[data-testid=my-bar-reports]", 0
    assert_select "[data-testid=my-bar-everything]", 0
  end

  test "Rapports et La totale sont dans le menu du compte de Michael" do
    @user.update_columns(email_address: User::PREVIEW_EMAILS.first)
    get activity_path
    assert_select "[data-testid=my-bar] a[data-testid=my-bar-reports][href=?]", reports_path, text: /Reporting/
    assert_select "[data-testid=my-bar] a[data-testid=my-bar-everything][href=?]", everything_path, text: /La totale/
  end
end
