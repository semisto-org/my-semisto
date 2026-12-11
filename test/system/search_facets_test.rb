require "application_system_test_case"

# Recherche (#11, art. 1097) — 2e ligne de facettes câblée sur le backend
# existant : auteur, masquer les chats, archivés, effacer + chips projets, et
# lignes de résultat enrichies (avatar + date). Capture desktop + mobile.
class SearchFacetsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Budget annuel", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Réunion budget lundi")
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Prévision budget T3")
  end

  test "the search page shows the facet bar and enriched results" do
    sign_in_as @user
    visit search_path(ancienne: 1, q: "budget")
    assert_selector "[data-testid=search-facets]"
    assert_selector "[data-testid=search-filters]"
    assert_selector "[data-testid=search-author-menu]"
    assert_selector "[data-testid=toggle-hide-chats]"
    assert_selector "[data-testid=toggle-archived]"
    assert_selector "[data-testid=search-result]", minimum: 2
    screenshot_responsive("search-facets")

    # Le menu Auteur s'ouvre (details natif).
    find("[data-testid=search-author-menu] summary").click
    assert_selector "[data-testid=author-any]", visible: true
    screenshot_responsive("search-author-menu")
  end
end
