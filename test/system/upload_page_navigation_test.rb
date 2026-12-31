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
    choisir_le_hub
    visit vault_path(@vault, ancienne: 1)

    # La vignette : l'aperçu rapide, tel qu'il était (rien n'est perdu).
    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    page.execute_script("document.querySelector('[data-testid=\"lightbox-close\"]').click()")
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    # Le titre : la page du fichier, dans l'app React (la v1 y redirige), avec sa spine entière.
    find("a[data-testid=vault-item-title]", text: "avatar.png").click
    assert_current_path chemin_react(@image), wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "avatar.png", wait: ATTENTE_SERVEUR
    assert_selector "img[alt='avatar.png']"
    assert_link "Télécharger avatar.png"
    assert_selector "section[aria-labelledby]", text: "Remplacer par une nouvelle version"
    assert_selector "section", text: "Versions d'avant (0)"
    assert_selector "ul[aria-label='Gestes sur le fichier']"
    assert_text "Plan de masse"
    screenshot_responsive "970-page-fichier"
  end

  test "la flèche suivant mène au fichier suivant du même coffre, et pas plus loin" do
    sign_in_as @user
    choisir_le_hub
    visit chemin_react(@image)
    neighbours = "nav[aria-label='Fichiers voisins du dossier']"

    # Premier fichier : pas de « précédent », un « suivant » vers le PDF.
    assert_selector "h1", text: "avatar.png", wait: ATTENTE_SERVEUR
    assert_no_selector "#{neighbours} a", text: "Précédent"
    find("#{neighbours} a", text: "Suivant").click
    assert_current_path chemin_react(@pdf), wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "document.pdf", wait: ATTENTE_SERVEUR
    screenshot_responsive "970-fleches"

    # Dernier fichier : le « suivant » disparaît plutôt que de pointer ailleurs.
    assert_no_selector "#{neighbours} a", text: "Suivant"
    find("#{neighbours} a", text: "Précédent").click
    assert_current_path chemin_react(@image), wait: ATTENTE_SERVEUR
  end

  # Le fil d'une page de fichier est celui de la v1 (partial partagé) : la page que `?ancienne=1` garde
  # servie le rend ; celui de l'écran React est prouvé dans `Fichier.test.tsx` (commentaires).
  test "un commentaire se poste depuis la page v1 d'un fichier et s'y relit" do
    sign_in_as @user
    visit upload_path(@image, ancienne: 1)

    assert_selector "form[action='#{upload_comments_path(@image)}']"
    editor = find("lexxy-editor [contenteditable]")
    editor.click
    editor.send_keys("Le plan est bon pour la parcelle nord")
    click_button "Commenter"
    assert_text "Le plan est bon pour la parcelle nord", wait: ATTENTE_SERVEUR
  end

  private

    def chemin_react(file) = "/app/projects/#{@project.id}/documents/file/#{file.id}"

    # L'écran React lit le hub de la session : on le choisit comme le fait la personne (`/hubs`).
    def choisir_le_hub
      visit hubs_path(ancienne: 1)
      within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
      assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
    end

    def attach_upload(filename, content_type, caption:)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new(caption: caption), title: filename)
      recording.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files", filename)),
                                       filename: filename, content_type: content_type)
      precuire_apercu!(recording.recordable.file) # #1042 — course d'aperçu ActiveStorage
      recording
    end
end
