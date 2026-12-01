require "test_helper"

# ISC-367 — une pièce jointe dans le corps d'un document doit être ouvrable, et
# un PDF doit s'y lire au lieu de rester une pastille grise. Le rendu vient d'un
# point unique (`active_storage/blobs/_blob`), donc ces probes gardent d'un coup
# tous les documents de l'app.
#
# Les assertions portent sur les CLASSES et les `href` : le corps d'un document
# passe par le désinfectant d'ActionText, qui retire les `data-*` (et `<object>`,
# `target`, `rel`). Un `data-testid` y serait invisible — s'y accrocher rendrait
# la probe verte pour de mauvaises raisons.
class DocumentAttachmentsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "un PDF joint est rendu en aperçu dans le corps, et son nom mène au fichier" do
    document = document_with_attachment("document.pdf", "application/pdf")
    href = blob_path_for(document)

    get document_path(document)
    assert_response :success

    # L'aperçu est rendu dans le corps du document, et il ouvre le PDF.
    assert_select "figure.attachment--preview img.attachment__pdf-page", 1
    assert_select "a.attachment__preview-link[href=?]", href, 1

    # La légende n'est plus inerte : le nom du fichier est un lien.
    caption = css_select("figcaption a.attachment__link").first
    assert caption.present?, "le nom du fichier doit être un lien"
    assert_equal href, caption["href"]
    assert_includes caption.text, "document.pdf"
  end

  test "le lien d'une pièce jointe est résolvable" do
    document = document_with_attachment("document.pdf", "application/pdf")

    get document_path(document)
    href = css_select("figcaption a.attachment__link").first["href"]

    get href
    assert_response :redirect # ActiveStorage redirige vers le service de stockage
    follow_redirect!
    assert_response :success
  end

  test "une image jointe reste rendue en image, et devient cliquable" do
    document = document_with_attachment("avatar.png", "image/png")

    get document_path(document)
    assert_response :success
    assert_select "figure.attachment--preview img.attachment__image", 1
    assert_select "a.attachment__preview-link[href=?]", blob_path_for(document), 1
    assert_select "figcaption a.attachment__link", 1
  end

  test "un type non rendable reste une pastille, mais cliquable" do
    document = document_with_attachment("sample.txt", "text/plain")

    get document_path(document)
    assert_response :success
    assert_select "figure.attachment--file", 1
    assert_select "figure.attachment--file img", 0
    assert_select "figcaption a.attachment__link[href=?]", blob_path_for(document), 1
  end

  # Le document doit rester lisible même quand son fichier a disparu — la pièce
  # jointe se dégrade, le texte autour ne bouge pas.
  test "un blob absent du disque ne casse pas le rendu du document" do
    document = document_with_attachment("document.pdf", "application/pdf")
    blob = attached_blob(document)
    blob.service.delete(blob.key)

    get document_path(document)
    assert_response :success
    assert_select "figcaption .attachment__unavailable", 1
    assert_select "a.attachment__link", 0
    assert_select "figure.attachment--preview", 0
    assert_select ".prose", 1                                  # le corps est bien rendu
    assert_select "figcaption .attachment__name", text: "document.pdf" # et il se nomme encore
  end

  private
    def document_with_attachment(filename, content_type)
      blob = ActiveStorage::Blob.create_and_upload!(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type)

      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Document.new, title: "Carte du bar")
      recording.recordable.update!(
        body: %(<div>Voici la carte.</div><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
      recording
    end

    def attached_blob(document)
      document.recordable.body.body.attachables.first
    end

    def blob_path_for(document)
      rails_blob_path(attached_blob(document), disposition: :inline, only_path: true)
    end
end
