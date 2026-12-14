require "application_system_test_case"

# ISC-366 — à l'écran, la liste du coffre doit se lire d'un coup d'œil : la photo
# pour une image, la première page pour un PDF, l'icône de type pour le reste.
# Les assertions portent sur les `src` (pas sur les pixels) ; la capture sert de
# preuve visuelle jointe à la PR.
class VaultThumbnailsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    attach_upload("avatar.png", "image/png", caption: "Plan de masse")
    attach_upload("document.pdf", "application/pdf", caption: "Compte rendu")
    attach_upload("sample.txt", "text/plain", caption: "Notes brutes")
  end

  test "le coffre montre la vignette des fichiers rendables et l'icône des autres" do
    sign_in_as @user
    visit vault_path(@vault, ancienne: 1)

    assert_selector "[data-testid=vault-item]", count: 3
    thumbnails = all("img[data-testid=vault-thumbnail]")
    assert_equal 2, thumbnails.size
    assert_equal 2, thumbnails.map { |img| img[:src] }.uniq.size

    # Le fichier texte n'a pas de rendu : il garde l'icône de type, qui est le repli.
    assert_selector "[data-testid=vault-thumbnail-fallback]", count: 1

    screenshot_responsive("docs-vault-thumbnails")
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
