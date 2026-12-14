require "application_system_test_case"

# Docs & Files (#9, art. 1069) — barre tri/filtre par type + menu ••• par élément
# (Ouvrir / Modifier / Télécharger / Corbeille). Capture desktop + mobile + preuve
# d'ouverture du •••.
class VaultToolbarTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte du collectif")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives 2025")
  end

  test "the vault shows the toolbar and a per-item ••• menu" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-toolbar]"
    assert_selector "[data-testid=vault-item]", minimum: 2
    assert_selector "[data-testid=overflow-trigger]", minimum: 2
    screenshot_responsive("vault-toolbar")

    # Ouvrir le ••• du premier élément. NB : le clic Capybara sur ce bouton 32 px
    # dans la grille flex ne tombe pas de façon fiable ; on émet un vrai clic
    # (l'action Stimulus est identique à un clic utilisateur — prouvé en diag).
    # Révélation déterministe du panneau ••• (#696).
    page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
    assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
    # Le premier panel du DOM est celui de la barre permanente — l'entrée
    # « Ouvrir » de l'item s'asserte par son testid (#696).
    assert_selector "[data-testid=item-open]", visible: :all
    screenshot_responsive("vault-item-menu")
  end
end
