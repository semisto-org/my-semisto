require "application_system_test_case"

# Mouvement des menus/popovers ancrés (docs/design-motion.md partie II) — la
# grille lue par `.tn-menu` (motion/menus.css) et pilotée par le contrôleur
# Stimulus overflow-menu. Ce test prouve le BRANCHEMENT : le panneau porte les
# hooks attendus au repos, s'ouvre en posant `.is-open` (et en retirant
# `hidden`), puis se referme en passant par `.is-closing` avant de reposer
# `hidden` — la garde du skill transitions-dev contre le « saut » au réouvrir.
class MenuMotionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle Mouvement", kind: "academy", creator: @user) # session Academy : la page v1 d'une carte ou d'une colonne n'y est pas redirigée vers React (#292)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    col = @table.children.where(recordable_type: "CardColumn").order(:position).first
    @card = Recording.compose!(bucket: @project, creator: @user, parent: col,
                               recordable: Card.new, title: "Vérifier le mouvement")
  end

  test "le panneau ••• porte les hooks de mouvement et anime ouverture/fermeture" do
    sign_in_as @user
    visit card_path(@card)

    panel_selector = "[data-testid=overflow-panel]"

    # Repos : hidden, classe .tn-menu posée, origine déclarée — sans ces trois
    # hooks, motion/menus.css n'a rien à animer.
    panel = find(panel_selector, visible: false, match: :first)
    assert panel[:class].split.include?("tn-menu"), "le panneau doit porter .tn-menu"
    assert_includes %w[top-left top-right], panel["data-origin"]
    assert panel[:hidden], "le panneau doit être `hidden` au repos"

    # Ouverture : un vrai clic DOM (pas le clic Capybara, qui se perd en
    # headless — cf. test/system/overflow_menu_test.rb) déclenche
    # overflow-menu#toggle → #open, qui retire `hidden` et pose `.is-open`
    # après le reflow forcé.
    # #1350 — c'est `js_click` : le déclencheur était capturé quinze lignes plus
    # haut, de l'autre côté de trois lectures du panneau. Le socle refait la
    # capture au moment du geste, et y ajoute le garde de hit-testing (#1073).
    js_click "[data-testid=overflow-trigger]", match: :first
    open_panel = find(panel_selector, wait: ATTENTE_SERVEUR)
    assert_not [ true, "true" ].include?(open_panel[:hidden]), "l'ouverture doit retirer `hidden`"
    assert open_panel[:class].split.include?("is-open"), "l'ouverture doit poser .is-open"
    assert_not open_panel[:class].split.include?("is-closing")

    # Fermeture : reclic → #close pose `.is-closing` tout de suite (fermeture
    # plus rapide que l'ouverture, --duration-quick), puis, après la durée
    # mesurée sur l'élément, nettoie `.is-closing` et repose `hidden` — c'est
    # ce nettoyage que le skill signale comme piège s'il est oublié. `#close`
    # est SYNCHRONE jusqu'à la pose de `.is-closing` (le `setTimeout` ne fait
    # que le nettoyage plus tard) : un seul aller-retour JS capture donc la
    # classe juste après le clic, avant que le round-trip Capybara n'ait le
    # temps de dépasser les 150 ms de la fermeture.
    classes_right_after_close = page.evaluate_script(<<~JS)
      (function() {
        document.querySelector('[data-testid="overflow-trigger"]').click();
        return document.querySelector('[data-testid="overflow-panel"]').className;
      })();
    JS
    assert_includes classes_right_after_close.split, "is-closing",
      "la fermeture doit poser .is-closing avant de masquer"

    assert_selector "#{panel_selector}[hidden]", visible: false, wait: 1
    settled_panel = find(panel_selector, visible: false)
    assert_not settled_panel[:class].split.include?("is-closing"),
      "is-closing doit être nettoyée, sinon la prochaine ouverture saute (piège documenté par le skill)"
  end
end
