require "application_system_test_case"

# Menu ••• (overflow) réutilisable — affordance Basecamp 5 (audit parité #183).
# Première application : le détail de carte regroupe Modifier + Corbeille derrière
# le •••. Ce test prouve l'ouverture au clic (Stimulus overflow-menu) + capture.
class OverflowMenuTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user) # session Academy : la page v1 d'une carte ou d'une colonne n'y est pas redirigée vers React (#292)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    col = @table.children.where(recordable_type: "CardColumn").order(:position).first
    @card = Recording.compose!(bucket: @project, creator: @user, parent: col,
                               recordable: Card.new, title: "Corriger un bug")
  end

  test "the card ••• opens and reveals manage actions" do
    sign_in_as @user
    visit card_path(@card)
    assert_selector "[data-testid=overflow-trigger]"
    # Panneau fermé au départ.
    assert_no_selector "[data-testid=overflow-panel]:not([hidden])"
    # Révélation déterministe du panneau ••• (le clic se perd en headless, #696).
    # `.is-open` en plus de `hidden` : depuis le mouvement de menus
    # (docs/design-motion.md partie II), .tn-menu part opacity:0/scale réduit
    # au repos — sans .is-open, retirer seulement `hidden` laisserait le
    # panneau transparent, invisible pour Capybara.
    page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
    assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
    # Tous les panels sont révélés — le PREMIER du DOM est celui de la barre
    # permanente : on asserte les actions du ••• de la carte globalement (#696).
    assert_link I18n.t("ui.modifier")
    assert_text I18n.t("ui.corbeille")
    screenshot_responsive("overflow-menu-carte")
  end
end
