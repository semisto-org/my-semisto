require "application_system_test_case"

# #815 — le glisser-déposer au navigateur. On ne peut pas simuler un vrai lâcher
# de fichier système ; on fabrique un `DataTransfer` et on émet les événements,
# ce qui exerce le contrôleur Stimulus, l'upload direct ActiveStorage et la
# soumission du formulaire — c'est-à-dire toute la chaîne, sauf la main.
# Source de la capture jointe à la PR.
class VaultDropTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @projet.project_memberships.find_or_create_by!(user: @user)
    @vault = @projet.install_tool!(kind: "vault", creator: @user).root_recording
    sign_in_as @user
  end

  test "le voile de dépôt apparaît quand des fichiers survolent la page" do
    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-dropzone]"
    assert_no_selector "[data-testid=vault-drop-overlay]", visible: true

    survoler_avec_fichiers
    assert_selector "[data-testid=vault-drop-overlay]", visible: true
    screenshot_fullpage("815-coffre-glisser-deposer")
  end

  test "lâcher deux fichiers les téléverse et les range dans le coffre" do
    visit vault_path(@vault, ancienne: 1)

    assert_selector "[data-testid=vault-item]", count: 0

    lacher_deux_fichiers

    # On attend LES CARTES, pas le texte : le libellé de progression contient lui
    # aussi « photo-1.txt », et s'y accrocher validait le test avant même que le
    # formulaire soit posté. L'ancre doit être ce que l'upload PRODUIT.
    assert_selector "[data-testid=vault-item]", count: 2, wait: 20

    titres = @vault.children.where(recordable_type: "Upload").map(&:title).sort
    assert_equal %w[photo-1.txt photo-2.txt], titres
  end

  private

  def survoler_avec_fichiers
    page.execute_script(<<~JS)
      const dt = new DataTransfer()
      dt.items.add(new File(["des octets"], "photo-1.txt", { type: "text/plain" }))
      const zone = document.querySelector("[data-testid=vault-dropzone]")
      zone.dispatchEvent(new DragEvent("dragenter", { dataTransfer: dt, bubbles: true }))
    JS
  end

  def lacher_deux_fichiers
    page.execute_script(<<~JS)
      const dt = new DataTransfer()
      dt.items.add(new File(["premier"], "photo-1.txt", { type: "text/plain" }))
      dt.items.add(new File(["second"], "photo-2.txt", { type: "text/plain" }))
      const zone = document.querySelector("[data-testid=vault-dropzone]")
      zone.dispatchEvent(new DragEvent("drop", { dataTransfer: dt, bubbles: true, cancelable: true }))
    JS
  end
end
