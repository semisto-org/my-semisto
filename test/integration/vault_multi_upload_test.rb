require "test_helper"

# #815 — verser PLUSIEURS fichiers dans le coffre. Le formulaire n'en acceptait
# qu'un, enfoui dans un menu à redéplier : verser les douze photos d'un chantier
# demandait douze allers-retours. Et il n'y avait aucun glisser-déposer.
class VaultMultiUploadTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @projet.project_memberships.find_or_create_by!(user: @user)
    @vault = @projet.install_tool!(kind: "vault", creator: @user).root_recording
  end

  def fichier(nom, contenu = "des octets")
    Rack::Test::UploadedFile.new(StringIO.new(contenu), "text/plain", original_filename: nom)
  end

  def signed_id(nom, contenu = "des octets")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(contenu), filename: nom,
                                           content_type: "text/plain").signed_id
  end

  # ── Plusieurs fichiers ──────────────────────────────────────────────────────
  test "trois fichiers postés d'un coup deviennent trois Uploads distincts" do
    assert_difference -> { @vault.children.where(recordable_type: "Upload").count }, 3 do
      post vault_uploads_path(@vault),
           params: { upload: { files: [ fichier("a.txt"), fichier("b.txt"), fichier("c.txt") ] } }
    end
    assert_redirected_to vault_path(@vault)

    titres = @vault.children.where(recordable_type: "Upload").map(&:title)
    assert_equal %w[a.txt b.txt c.txt], titres.sort
    @vault.children.where(recordable_type: "Upload").each do |r|
      assert r.recordable.file.attached?, "#{r.title} porte bien son fichier"
    end
  end

  # L'ancienne forme reste postée par d'autres appelants : la casser pour changer
  # cet écran serait payer deux fois.
  test "l'ancienne forme à un seul fichier fonctionne toujours" do
    assert_difference -> { @vault.children.where(recordable_type: "Upload").count }, 1 do
      post vault_uploads_path(@vault), params: { upload: { file: fichier("seul.txt") } }
    end
    assert_equal "seul.txt", @vault.children.where(recordable_type: "Upload").sole.title
  end

  test "le champ du menu accepte plusieurs fichiers" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    champ = css_select("[data-testid=vault-upload-field]").sole
    assert_equal "multiple", champ["multiple"]
    assert_equal "upload[files][]", champ["name"]
  end

  test "aucun fichier reçu : on le dit au lieu de planter" do
    assert_no_difference -> { Recording.count } do
      post vault_uploads_path(@vault), params: { upload: { files: [ "" ] } }
    end
    assert_redirected_to vault_path(@vault)
    assert flash[:alert].present?
  end

  # ── L'échec d'un fichier n'avale pas les autres ─────────────────────────────
  # Le plafond est abaissé le temps du test plutôt que de fabriquer un fichier de
  # 5 Go : c'est la VRAIE validation (`file_within_size_limit`, sur `byte_size` du
  # blob) qui refuse, pas une simulation. Restauré dans un `ensure`.
  def avec_plafond(octets)
    original = Upload.instance_method(:max_file_bytes)
    Upload.define_method(:max_file_bytes) { octets }
    yield
  ensure
    Upload.define_method(:max_file_bytes, original)
  end

  test "un fichier trop lourd ne fait pas perdre les autres, et se nomme" do
    avec_plafond(20) do
      assert_difference -> { @vault.children.where(recordable_type: "Upload").count }, 2 do
        post vault_uploads_path(@vault),
             params: { upload: { files: [ fichier("a.txt", "court"),
                                          fichier("enorme.txt", "x" * 500),
                                          fichier("c.txt", "court") ] } }
      end
    end

    assert flash[:alert].present?, "l'échec se dit"
    assert_match "enorme.txt", flash[:alert], "…et il NOMME le fichier fautif"
    assert_equal %w[a.txt c.txt], @vault.children.where(recordable_type: "Upload").map(&:title).sort
  end

  # Un Upload sans fichier occuperait le coffre en promettant un document qu'on
  # ne pourrait jamais ouvrir.
  test "un fichier refusé ne laisse aucun Upload vide derrière lui" do
    avec_plafond(20) do
      post vault_uploads_path(@vault), params: { upload: { files: [ fichier("enorme.txt", "x" * 500) ] } }
    end

    assert_equal 0, @vault.children.where(recordable_type: "Upload").count,
      "un Upload sans fichier occuperait le coffre en promettant un document qu'on ne pourrait pas ouvrir"
  end

  # ── Le glisser-déposer (côté serveur : des signed_id) ───────────────────────
  test "des signed_id déposés deviennent des Uploads nommés" do
    ids = [ signed_id("photo-1.txt"), signed_id("photo-2.txt") ]

    assert_difference -> { @vault.children.where(recordable_type: "Upload").count }, 2 do
      post vault_uploads_path(@vault), params: { upload: { signed_ids: ids } }
    end

    assert_equal %w[photo-1.txt photo-2.txt], @vault.children.where(recordable_type: "Upload").map(&:title).sort
  end

  test "l'écran du coffre porte la zone de dépôt et son formulaire" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-dropzone]", 1
    assert_select "[data-testid=vault-drop-overlay]", 1
    assert_select "[data-testid=vault-drop-form]", 1
    assert_equal rails_direct_uploads_url,
                 css_select("[data-testid=vault-dropzone]").sole["data-vault-drop-direct-upload-url-value"]
  end

  # ── Dans un DOSSIER ─────────────────────────────────────────────────────────
  # Un dossier EST un coffre (`Vault` enfant d'un `Vault`) : le même chemin sert,
  # et les fichiers doivent atterrir DANS le dossier, pas à la racine.
  test "déposer dans un sous-dossier y range les fichiers" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                 recordable: Vault.new, title: "Chantier 2027")

    post vault_uploads_path(dossier), params: { upload: { files: [ fichier("a.txt"), fichier("b.txt") ] } }

    assert_equal 2, dossier.children.where(recordable_type: "Upload").count
    assert_equal 0, @vault.children.where(recordable_type: "Upload").count, "rien à la racine"
    assert_redirected_to vault_path(dossier)
  end

  test "le sous-dossier porte lui aussi la zone de dépôt" do
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                 recordable: Vault.new, title: "Chantier 2027")

    get vault_path(dossier, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-dropzone]", 1
  end

  # ── L'accès ─────────────────────────────────────────────────────────────────
  test "un non-membre d'un projet invite_only ne peut rien déposer" do
    @projet.update!(access: "invite_only")
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    sign_in_as autre
    post switch_hub_path(@hub)

    # #1170 — le dépôt reste refusé, et le refus vient du MODÈLE : 403, pas 404.
    assert_no_difference -> { Recording.count } do
      post vault_uploads_path(@vault), params: { upload: { files: [ fichier("a.txt") ] } }
    end
    assert_response :forbidden
  end
end
