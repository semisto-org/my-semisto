require "test_helper"

# #253 — formats FR rendus : semaine au lundi (agenda + calendrier), dates
# canoniques via l(), espace insécable avant les deux-points.
#
# `view: "calendar"` sur les deux tests d'en-tête de semaine : ils mesurent la
# rangée « lun…dim » de la GRILLE, passée derrière le sélecteur de vue par #580
# (le calendrier s'ouvre désormais sur l'agenda, VISUAL-SPEC.md §12).
class FrFormatsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "the hub calendar grid starts on Monday (LUN…DIM)" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-grid] [data-testid=calendar-weekday]" do |cells|
      assert_equal %w[lun mar mer jeu ven sam dim], cells.map { |c| c.text.strip }
    end
  end

  test "message board dates use the canonical %d/%m/%Y (leading zero)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    msg = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Réunion")
    msg.update_column(:created_at, Time.zone.local(2026, 7, 6, 15, 54))

    get message_board_path(board, ancienne: 1)
    assert_response :success
    # Canonique %d/%m/%Y : jour à deux chiffres (l'ancien %-d aurait rendu « 6/07/2026 »).
    assert_includes response.body, "06/07/2026"
  end

  test "search title uses a non-breaking thin space before the colon" do
    get search_path(ancienne: 1, q: "jardin")
    assert_response :success
    assert_includes response.body, "&#8239;: « jardin »"
  end
end
