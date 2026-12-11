require "application_system_test_case"

# Recherche (#11, art. 1176) — lignes de résultat enrichies : icône d'outil,
# libellé FR du type, extrait surligné (terme en surbrillance), auteur + date,
# et texte de tips. Capture desktop + mobile.
class SearchExcerptTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Budget annuel", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    m1 = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Note de cadrage")
    m1.recordable.update!(body: "<div>Le prévisionnel budget 2026 doit être relu avant la réunion de lundi.</div>")
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Réunion budget lundi")
  end

  test "search results show highlighted excerpts, tool icon and a tip" do
    sign_in_as @user
    visit search_path(ancienne: 1, q: "budget")
    assert_selector "[data-testid=search-result]", minimum: 2
    assert_selector "[data-testid=search-result-icon]", minimum: 2
    assert_selector "[data-testid=search-excerpt] mark", minimum: 1
    assert_selector "[data-testid=search-tip]"
    screenshot_responsive("search-excerpt")
  end
end
