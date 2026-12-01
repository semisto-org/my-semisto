require "application_system_test_case"

# #970 — la porte de la page d'un fichier, et les flèches qui la parcourent.
#
# Le titre d'un fichier prévisualisable ouvrait la lightbox : on voyait le
# fichier, et rien d'autre. Sa page portait déjà commentaires, boost, abonnés,
# versions et notes — il manquait le chemin pour y entrer. Ce test suit le geste
# de bout en bout, dans un vrai navigateur : titre → page, vignette → aperçu,
# flèche → fichier suivant, et un commentaire posté depuis la page.
class UploadPageNavigationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @image = attach_upload("avatar.png", "image/png", caption: "Plan de masse")
    @pdf   = attach_upload("document.pdf", "application/pdf", caption: "Compte rendu")
  end

  test "le titre mène à la page du fichier, la vignette garde l'aperçu rapide" do
    sign_in_as @user
    visit vault_path(@vault)

    # La vignette : l'aperçu rapide, tel qu'il était (rien n'est perdu).
    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    page.execute_script("document.querySelector('[data-testid=\"lightbox-close\"]').click()")
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    # Le titre : la page du fichier, avec sa spine entière.
    find("a[data-testid=vault-item-title]", text: "avatar.png").click
    assert_current_path upload_path(@image)
    assert_selector "h1", text: "avatar.png", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid='upload-preview'] img"
    assert_selector "[data-testid='upload-download']"
    assert_selector "[data-testid='upload-replace-form']"
    assert_selector "[data-testid='upload-versions']"
    assert_selector "[data-testid='spine-actions']"
    assert_selector "[data-testid='comment-thread']"
    screenshot_responsive "970-page-fichier"
  end

  test "la flèche suivant mène au fichier suivant du même coffre, et pas plus loin" do
    sign_in_as @user
    visit upload_path(@image)

    # Premier fichier : pas de « précédent », un « suivant » vers le PDF.
    assert_no_selector "[data-testid=upload-prev]"
    find("[data-testid=upload-next]").click
    assert_current_path upload_path(@pdf)
    assert_selector "h1", text: "document.pdf", wait: ATTENTE_SERVEUR
    screenshot_responsive "970-fleches"

    # Dernier fichier : le « suivant » disparaît plutôt que de pointer ailleurs.
    assert_no_selector "[data-testid=upload-next]"
    find("[data-testid=upload-prev]").click
    assert_current_path upload_path(@image)
  end

  test "un commentaire se poste depuis la page d'un fichier et s'y relit" do
    sign_in_as @user
    visit upload_path(@image)

    assert_selector "form[action='#{upload_comments_path(@image)}']"
    editeur = find("lexxy-editor [contenteditable]")
    editeur.click
    editeur.send_keys("Le plan est bon pour la parcelle nord")
    click_button "Commenter"
    assert_text "Le plan est bon pour la parcelle nord", wait: ATTENTE_SERVEUR
  end

  private

    def attach_upload(filename, content_type, caption:)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new(caption: caption), title: filename)
      recording.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files", filename)),
                                       filename: filename, content_type: content_type)
      precuire_apercu!(recording.recordable.file) # #1042 — course d'aperçu ActiveStorage
      recording
    end
end
