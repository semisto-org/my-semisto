require "application_system_test_case"

# #1025 — le geste complet, dans un vrai navigateur : Michael désactive « Cartes »
# depuis les Paramètres du hub, l'outil quitte le dock d'un projet QUI L'AVAIT,
# puis il le réactive et tout revient. C'est la seule preuve qui répond à la
# question que Michael se posera devant l'écran : « est-ce que ça marche en un
# clic, et est-ce que je récupère tout ? »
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
  def bascule_sur_le_hub!
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def capture_390(nom)
    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      deborde = page.evaluate_script(
        "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
      )
      assert_not deborde, "#{nom} déborde horizontalement à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
      page.save_screenshot(Rails.root.join("tmp", "screenshots", "#{nom}-mobile390.png").to_s)
    end
  end

  test "désactiver Cartes vide le dock du projet, réactiver le ramène" do
    FileUtils.mkdir_p(Rails.root.join("tmp", "screenshots"))
    sign_in_as @user
    bascule_sur_le_hub!
    visit hub_settings_tools_path

    # ── L'écran, tous outils actifs
    assert_selector "[data-testid=hub-tool-toggle-card_table]"
    assert_text I18n.t("ui.tools_state_active")
    screenshot_fullpage("1025-outils-avant")
    capture_390("1025-outils-avant")

    # ── Le dock du projet, AVANT
    visit project_path(@project)
    assert_selector "[data-tool-kind=card_table]"
    screenshot_fullpage("1025-dock-avant")
    capture_390("1025-dock-avant")

    # ── Le geste
    visit hub_settings_tools_path
    accept_confirm { js_click("[data-testid=hub-tool-toggle-card_table]") }
    assert_selector "[data-testid=hub-tool-state-card_table]", text: I18n.t("ui.tools_state_disabled")
    assert_equal [ "card_table" ], @hub.reload.disabled_tools
    screenshot_fullpage("1025-outils-apres")
    capture_390("1025-outils-apres")

    # ── Le dock du projet, APRÈS : l'outil a quitté un projet QUI L'AVAIT
    visit project_path(@project)
    assert_no_selector "[data-tool-kind=card_table]"
    assert_selector "[data-tool-kind=message_board]", count: 1
    screenshot_fullpage("1025-dock-apres")
    capture_390("1025-dock-apres")

    # ── Le retour : rien n'était détruit
    visit hub_settings_tools_path
    js_click("[data-testid=hub-tool-toggle-card_table]")
    assert_selector "[data-testid=hub-tool-state-card_table]", text: I18n.t("ui.tools_state_active")

    visit project_path(@project)
    assert_selector "[data-tool-kind=card_table]", count: 1
  end
end
