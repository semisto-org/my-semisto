require "application_system_test_case"

# Docs & Files (#9, ISC-154) — multi-sélection + barre d'actions groupées. Capture.
class VaultBulkTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte du collectif")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Compte-rendu AG")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives 2025")
  end

  test "selecting items reveals the bulk actions bar" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-select-box]", minimum: 3
    assert_no_selector "[data-testid=vault-bulk-bar]:not([hidden])"

    # Cocher deux éléments révèle la barre (via l'événement réel — clic checkbox
    # peu fiable sous selenium).
    page.execute_script(<<~JS)
      document.querySelectorAll('[data-testid="vault-select-box"]').forEach(function(cb, i){
        if (i < 2) { cb.checked = true; cb.dispatchEvent(new Event('change', { bubbles: true })); }
      });
    JS
    assert_selector "[data-testid=vault-bulk-bar]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-bulk-select-target=count]", text: "2"
    screenshot_responsive("vault-bulk")
  end
end
