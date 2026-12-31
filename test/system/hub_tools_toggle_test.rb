require "application_system_test_case"

# #1025 : ce que la bascule d'un outil fait au PROJET, dans un vrai navigateur :
# « Cartes » désactivé dans le hub, l'outil quitte le dock d'un projet QUI L'AVAIT ;
# réactivé, tout revient. L'écran des outils est en React (la page v1 redirige) : le
# geste y est prouvé par l'API (`api_parity_settings_test`, « outils : renommer,
# désactiver, réactiver ») et par vitest ; ici on garde la seule preuve qui ne
# s'obtient qu'au navigateur, sur la page du projet, toujours servie par la v1.
class HubToolsToggleTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Verger de démonstration", kind: "circle",
                               access: "all_access", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.install_tool!(kind: "card_table", creator: @user)
    @project.install_tool!(kind: "message_board", creator: @user)
  end

  # `users(:one)` est admin de DEUX hubs (fixtures) et le hub courant retombe sur
  # « la première adhésion » : on choisit explicitement, par le vrai sélecteur de
  # hub, sinon le projet du test serait cherché dans le mauvais tenant.
  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def capture_390(name)
    on_mobile do |width|
      assert_equal 390, width, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      overflowed = page.evaluate_script(
        "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
      )
      assert_not overflowed, "#{name} déborde horizontalement à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
      page.save_screenshot(Rails.root.join("tmp", "screenshots", "#{name}-mobile390.png").to_s)
    end
  end

  test "désactiver Cartes vide le dock du projet, réactiver le ramène" do
    FileUtils.mkdir_p(Rails.root.join("tmp", "screenshots"))
    sign_in_as @user
    switched_to_hub!

    # ── Le dock du projet, AVANT
    visit project_path(@project, ancienne: 1)
    assert_selector "[data-tool-kind=card_table]"
    screenshot_fullpage("1025-dock-avant")
    capture_390("1025-dock-avant")

    # ── Le geste (celui de l'API, que l'écran React appelle)
    @hub.disable_tool!("card_table")
    assert_equal [ "card_table" ], @hub.reload.disabled_tools

    # ── Le dock du projet, APRÈS : l'outil a quitté un projet QUI L'AVAIT
    visit project_path(@project, ancienne: 1)
    assert_no_selector "[data-tool-kind=card_table]"
    assert_selector "[data-tool-kind=message_board]", count: 1
    screenshot_fullpage("1025-dock-apres")
    capture_390("1025-dock-apres")

    # ── Le retour : rien n'était détruit
    @hub.enable_tool!("card_table")
    assert_equal [], @hub.reload.disabled_tools

    visit project_path(@project, ancienne: 1)
    assert_selector "[data-tool-kind=card_table]", count: 1
  end
end
