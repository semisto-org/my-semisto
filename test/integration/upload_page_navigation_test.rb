require "test_helper"

# #970 — le chemin vers la page d'un fichier, et les flèches qui la parcourent.
#
# Le titre d'un fichier prévisualisable ouvrait la LIGHTBOX : on voyait le
# fichier, et rien d'autre — ni commentaires, ni boost, ni abonnement, ni
# versions, ni notes. Sa page portait déjà tout cela ; il n'y avait pas de porte
# pour y entrer. Ce test épingle la porte (le titre est un lien) et le voisinage
# (les flèches restent dans le coffre).
class UploadPageNavigationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "le titre d'un fichier prévisualisable est un lien vers sa page, l'aperçu vit sur la vignette" do
    image = attach_upload("avatar.png", "image/png")

    get vault_path(@vault, ancienne: 1)
    assert_response :success

    # Le titre : un VRAI lien, pas un bouton de lightbox.
    assert_select "a[href=?]", upload_path(image), text: "avatar.png"
    assert_select "button[data-testid=vault-preview]", text: "avatar.png", count: 0

    # Le geste d'aperçu n'est pas perdu : il vit sur la vignette, qui reste un
    # déclencheur de lightbox portant l'URL du fichier.
    assert_select "button[data-testid=vault-preview][data-lightbox-type-param=image]", 1 do
      assert_select "img[data-testid=vault-thumbnail]", 1
    end
  end

  test "un fichier non prévisualisable garde son lien et n'ouvre aucun aperçu" do
    text = attach_upload("sample.txt", "text/plain")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", upload_path(text), text: "sample.txt"
    assert_select "button[data-testid=vault-preview]", 0
  end

  test "un fichier au milieu du coffre porte les deux flèches, vers ses voisins" do
    first = attach_upload("avatar.png", "image/png")
    middle  = attach_upload("document.pdf", "application/pdf")
    last = attach_upload("sample.txt", "text/plain")

    get upload_path(middle, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-neighbours]", 1
    assert_select "a[data-testid=upload-prev][href=?]", upload_path(first), 1
    assert_select "a[data-testid=upload-next][href=?]", upload_path(last), 1
  end

  test "le premier fichier n'a pas de précédent, le dernier pas de suivant" do
    first = attach_upload("avatar.png", "image/png")
    last = attach_upload("document.pdf", "application/pdf")

    get upload_path(first, ancienne: 1)
    assert_response :success
    assert_select "a[data-testid=upload-prev]", 0
    assert_select "a[data-testid=upload-next][href=?]", upload_path(last), 1

    get upload_path(last, ancienne: 1)
    assert_response :success
    assert_select "a[data-testid=upload-prev][href=?]", upload_path(first), 1
    assert_select "a[data-testid=upload-next]", 0
  end

  test "un fichier seul dans son dossier ne rend aucune flèche" do
    single = attach_upload("avatar.png", "image/png")

    get upload_path(single, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-neighbours]", 0
  end

  # LA FRONTIÈRE DU COFFRE. Un dossier EST un coffre : le dernier fichier d'un
  # sous-dossier ne doit pas envoyer vers le premier fichier du dossier parent —
  # la flèche promet « la ligne d'à côté », pas « un fichier ailleurs ».
  test "les flèches ne franchissent pas la frontière du dossier" do
    attach_upload("avatar.png", "image/png")            # dans le coffre racine
    subfolder = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                      recordable: Vault.new, title: "Chantier nord")
    range = attach_upload("document.pdf", "application/pdf", parent: subfolder)

    get upload_path(range, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-neighbours]", 0
  end

  # L'ordre des flèches est celui de la LISTE : même source (`VaultOrdering`),
  # donc la flèche « suivant » mène à la ligne d'en dessous, et pas ailleurs.
  test "l'ordre des voisins suit l'ordre d'affichage du coffre" do
    three = [ "avatar.png", "document.pdf", "sample.txt" ].map { |f| attach_upload(f, "application/octet-stream") }

    get vault_path(@vault, ancienne: 1)
    list = css_select("a[data-testid=vault-item-title]").map { |a| a["href"] }
    assert_equal three.map { |r| upload_path(r) }, list

    get upload_path(three[1], ancienne: 1)
    assert_select "a[data-testid=upload-prev][href=?]", upload_path(three[0]), 1
    assert_select "a[data-testid=upload-next][href=?]", upload_path(three[2]), 1
  end

  # « La totale » ne monte pas la lightbox : le titre y mène à la page du fichier
  # (il n'ouvrait RIEN avant — un bouton d'aperçu sans modale derrière).
  test "depuis La totale, le titre d'un fichier mène à sa page et aucun aperçu mort ne traîne" do
    image = attach_upload("avatar.png", "image/png")

    get everything_files_path(ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", upload_path(image)
    assert_select "button[data-testid=vault-preview]", 0
  end

  # #651 — le bloc de références croisées, hérité par le fil de commentaires :
  # la page d'un fichier le rend comme les autres pages de recordable.
  test "la page d'un fichier rend le bloc Références croisées quand il y en a" do
    file = attach_upload("avatar.png", "image/png")
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new(body: "Voir le plan"), title: "Plan du chantier")
    RecordingReference.create!(source_recording: message, target_recording: file)

    get upload_path(file, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=recording-references] [data-testid=recording-reference]", minimum: 1
  end

  # Isolation hub : un fichier d'un autre hub reste introuvable, flèches comprises.
  test "un fichier d'un autre hub est introuvable" do
    other_project = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @user)
    vault = other_project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    file = Recording.compose!(bucket: other_project, creator: @user, parent: vault,
                                 recordable: Upload.new, title: "secret.png")

    # Hub courant = wallonie → le fichier de catalunya est hors de portée (404).
    get upload_path(file, ancienne: 1)
    assert_response :not_found
  end

  private

    def attach_upload(filename, content_type, parent: nil)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: parent || @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type)
      recording
    end
end
