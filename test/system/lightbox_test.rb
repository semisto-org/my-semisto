require "application_system_test_case"

# Docs & Files (#9, art. 1069) — aperçu en lightbox : cliquer une image du coffre
# l'ouvre en modale sans naviguer, et l'aperçu se navigue d'un fichier à l'autre
# (flèches + clavier), s'ouvre en taille réelle et se télécharge. Capture desktop + mobile.
class LightboxTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @image = attach_upload("avatar.png", "image/png", caption: "Plan de masse")
    @pdf   = attach_upload("document.pdf", "application/pdf", caption: "Compte rendu")
  end

  test "clicking an image opens the lightbox preview" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-preview]", count: 2
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])"

    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=lightbox-modal] img[src]"
    screenshot_responsive("docs-lightbox")

    # Fermeture (le clic sur le petit ✕ est peu fiable sous selenium → vrai clic JS).
    page.execute_script("document.querySelector('[data-testid=\"lightbox-close\"]').click()")
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
  end

  test "arrows walk through the previewable files and report the position" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    # Deux aperçus : les flèches sont offertes, le compteur situe l'aperçu courant.
    assert_selector "[data-testid=lightbox-next]:not([hidden])"
    assert_selector "[data-testid=lightbox-prev]:not([hidden])"
    assert_equal "1 / 2", find("[data-testid=lightbox-counter]").text

    click_testid("lightbox-next")
    assert_equal "2 / 2", find("[data-testid=lightbox-counter]").text
    # Le second fichier est le PDF : c'est l'embed qui porte l'aperçu, pas l'image.
    assert_selector "[data-testid=lightbox-modal] embed:not([hidden])"

    # La navigation boucle — au bout de la grille on revient au premier aperçu.
    click_testid("lightbox-next")
    assert_equal "1 / 2", find("[data-testid=lightbox-counter]").text
    assert_selector "[data-testid=lightbox-modal] img:not([hidden])"

    # Clavier : ← / → naviguent comme les flèches (art. 1069).
    page.send_keys(:arrow_right)
    assert_equal "2 / 2", find("[data-testid=lightbox-counter]").text
    page.send_keys(:arrow_left)
    assert_equal "1 / 2", find("[data-testid=lightbox-counter]").text
    screenshot_responsive("docs-lightbox-navigation")
  end

  test "the preview offers full size and download for the file on screen" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    image_blob = @image.recordable.file
    assert_equal rails_blob_path(image_blob, disposition: "inline", only_path: true),
                 relative_href("lightbox-fullsize")
    assert_equal rails_blob_path(image_blob, disposition: "attachment", only_path: true),
                 relative_href("lightbox-download")

    # Les deux liens suivent l'aperçu courant, ils ne restent pas sur le premier fichier.
    click_testid("lightbox-next")
    pdf_blob = @pdf.recordable.file
    assert_equal rails_blob_path(pdf_blob, disposition: "attachment", only_path: true),
                 relative_href("lightbox-download")
  end

  test "a lone previewable file gets no navigation chrome" do
    @pdf.recordable.file.purge
    @pdf.destroy!
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)
    first("[data-testid=vault-preview]").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    assert_selector "[data-testid=lightbox-next][hidden]", visible: :all
    assert_selector "[data-testid=lightbox-prev][hidden]", visible: :all
    assert_selector "[data-testid=lightbox-counter][hidden]", visible: :all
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

    # Les boutons en overlay de la modale sont peu fiables au clic selenium.
    def click_testid(testid)
      page.execute_script("document.querySelector('[data-testid=\"#{testid}\"]').click()")
    end

    # Le href rendu est absolu (host de test) ; la disposition vit dans la query,
    # que `URI#path` jetterait — on compare donc chemin ET query.
    def relative_href(testid)
      uri = URI.parse(find("[data-testid=#{testid}]")[:href])
      [ uri.path, uri.query ].compact.join("?")
    end
end
