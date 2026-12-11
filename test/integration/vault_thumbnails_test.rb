require "test_helper"

# ISC-366 — la liste du coffre montre ce qu'elle contient. Une image y affiche sa
# propre vignette, un PDF sa première page ; tout ce qui n'a pas de rendu garde
# l'icône de type, y compris — et surtout — le cas du blob dont le fichier a
# disparu du disque (base de dev importée), qui doit passer par le repli plutôt
# que de laisser la vignette répondre 404.
class VaultThumbnailsTest < ActionDispatch::IntegrationTest
  REPRESENTATION_PREFIX = "/rails/active_storage/representations".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "une image et un PDF affichent deux vignettes distinctes" do
    image = attach_upload("avatar.png", "image/png")
    pdf   = attach_upload("document.pdf", "application/pdf")

    get vault_path(@vault, ancienne: 1)
    assert_response :success

    sources = css_select("img[data-testid='vault-thumbnail']").map { |img| img["src"] }
    assert_equal 2, sources.size, "les deux fichiers prévisualisables doivent porter une vignette"
    assert sources.all? { |src| src.include?(REPRESENTATION_PREFIX) },
           "la vignette doit être une représentation ActiveStorage, pas le blob brut : #{sources.inspect}"
    assert_equal 2, sources.uniq.size, "l'image et le PDF ne peuvent pas partager la même vignette"

    # Chaque vignette pointe bien SON fichier (et pas celle du voisin).
    assert sources.any? { |src| src.include?(image.recordable.file.blob.signed_id) }
    assert sources.any? { |src| src.include?(pdf.recordable.file.blob.signed_id) }
  end

  test "un type sans rendu possible garde l'icône de type" do
    attach_upload("sample.txt", "text/plain")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "img[data-testid='vault-thumbnail']", 0
    assert_select "[data-testid='vault-thumbnail-fallback']", 1
  end

  # Le cas qui a déjà mordu ailleurs dans le projet : la base est importée, les
  # blobs sont référencés mais les fichiers ne sont pas là. La liste doit rester
  # lisible et ne demander aucune vignette impossible.
  test "un blob absent du disque retombe sur l'icône, sans erreur ni 404" do
    upload = attach_upload("avatar.png", "image/png")
    blob = upload.recordable.file.blob
    blob.service.delete(blob.key)
    assert_not blob.service.exist?(blob.key)

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "img[data-testid='vault-thumbnail']", 0
    assert_select "[data-testid='vault-thumbnail-fallback']", 1
  end

  # « Servies depuis un cache » : la variante est produite à la première demande
  # puis retrouvée telle quelle — deux affichages de la liste ne la recalculent pas.
  #
  # #873 — la réponse était un 302 (route redirect) ; elle est maintenant un 200
  # servi par le proxy. Ce n'est pas un détail d'assertion : c'est LE correctif.
  # La route redirect coûtait un aller-retour de plus et sortait en
  # `max-age=0, must-revalidate`, donc les 77 vignettes d'un coffre étaient
  # redemandées à chaque visite et la liste mettait des dizaines de secondes à se
  # remplir. On épingle donc le code ET l'en-tête, pas seulement le compte de
  # `VariantRecord`.
  test "la vignette est produite une fois puis servie depuis la variante stockée" do
    upload = attach_upload("avatar.png", "image/png")
    representation_path = thumbnail_src_for(upload)

    assert_difference -> { ActiveStorage::VariantRecord.count }, 1 do
      get representation_path
      assert_response :success
      assert_includes response.headers["Cache-Control"].to_s, "immutable"
    end

    assert_no_difference -> { ActiveStorage::VariantRecord.count } do
      get representation_path
      assert_response :success
    end
  end

  private
    def attach_upload(filename, content_type)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type)
      recording
    end

    # Relit la vignette telle que la page la rend, plutôt que de la reconstruire —
    # le test suit ainsi ce que voit vraiment le navigateur.
    def thumbnail_src_for(upload)
      get vault_path(@vault, ancienne: 1)
      assert_response :success
      src = css_select("img[data-testid='vault-thumbnail']").first&.[]("src")
      assert src.present?, "aucune vignette rendue pour #{upload.title}"
      src
    end
end
