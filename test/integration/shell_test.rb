require "test_helper"

# ISC-11 (header dropdown + hub selector) and ISC-12 (My Bar) — the Basecamp shell
# is the application layout, rendered on every authenticated page.
class ShellTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))
  end

  test "the shell renders the header, hub context and My Bar" do
    get root_path(ancienne: 1)
    assert_response :success

    # Header dropdown (ISC-11)
    assert_match "My Semisto", response.body
    # Current hub context (hub selector) — ISC-11
    assert_match hubs(:wallonie).name, response.body

    # My Bar (ISC-12). Depuis la parité des « trays » (2026-08-01), les quatre
    # éléments centraux ne sont plus des liens mais des panneaux ancrés : on
    # vérifie leur présence sous cette forme. Les autres restent des liens.
    # #784 — « Mes tâches » a quitté la famille des panneaux : son onglet charge
    # la popup (overlay large) dans une frame vide posée hors du <footer>.
    assert_select "[data-testid=tray-toggle-tasks][data-turbo-frame=?]", "my-tasks-popup"
    assert_select "turbo-frame#my-tasks-popup"
    assert_select "[data-testid=tray-events]"
    assert_select "[data-testid=tray-bookmarks]"
    assert_select "[data-testid=tray-notes]"
    assert_select "a[href=?]", calendar_path
    # #770 — « Mes timesheets » est devenue le sixième panneau : le lien vers la
    # page complète vit désormais DANS le frame (« Voir tout »), chargé à la
    # première ouverture. Ce qui se vérifie dans le shell, c'est donc le panneau.
    assert_select "[data-testid=tray-timesheets]"
  end

  # ISC-76 — a top-left "Accueil" (home) button must appear on every internal page,
  # returning to the homepage. The button lives in the global layout header.
  test "every internal page shows a top-left Accueil button linking to root (ISC-76)" do
    # Use an internal page that is NOT the homepage itself.
    get calendar_path(ancienne: 1)
    assert_response :success

    assert_select "header a[data-testid=?][href=?]", "home-button", root_path
    assert_select "a[data-testid=?][aria-label=?]", "home-button", I18n.t("ui.accueil")
  end

  # ISC-78 — global keyboard shortcuts controller + help overlay are wired in the layout.
  test "the layout wires keyboard shortcuts and a help overlay" do
    get root_path(ancienne: 1)
    assert_select "body[data-controller~=?]", "keyboard"
    assert_select "[data-testid=kbd-help]"
    # 1131 — the help overlay documents the Home (1) and Activity (⇧A) shortcuts.
    assert_match I18n.t("ui.kbd_home"), response.body
    assert_match I18n.t("ui.kbd_activity"), response.body
  end
end
