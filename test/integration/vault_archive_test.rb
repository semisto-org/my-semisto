require "test_helper"

# ISC-158 — la chaîne de livraison de l'archive du coffre. La fonction était
# complète ; ce qui manquait, c'est qu'elle soit OBSERVABLE et HONNÊTE : une
# attente qui cesse d'elle-même, et un blob absent qui le dit au lieu de répondre
# 404 quand on clique.
class VaultArchiveTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "demander l'archive enfile le job et montre une attente" do
    assert_enqueued_with(job: VaultZipJob) do
      get download_vault_path(@vault)
    end
    assert_redirected_to vault_path(@vault)
    assert @vault.recordable.reload.archive_requested_at.present?

    # La racine d'un coffre mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_select "[data-testid='vault-archive-preparing']", 1
    assert_select "[data-testid='vault-archive-download']", 0
  end

  test "un lecteur qui demande l'archive est refusé, et l'archive prête reste attachée" do
    get download_vault_path(@vault)
    perform_enqueued_jobs
    assert @vault.recordable.reload.archive_ready?
    request_before = @vault.recordable.archive_requested_at

    reader = users(:two)
    @project.update!(access: "invite_only")
    assert_not @project.writable_by?(reader), "le décor : l'autre ne fait que lire"
    sign_in_as reader
    post switch_hub_path(@hub)

    assert_no_enqueued_jobs(only: VaultZipJob) do
      get download_vault_path(@vault)
    end
    assert_response :forbidden
    assert @vault.recordable.reload.archive.attached?, "un lecteur ne détruit pas l'archive partagée"
    assert_equal request_before, @vault.recordable.reload.archive_requested_at
  end

  test "une fois le job exécuté, l'archive est attachée et le lien remplace l'attente" do
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: Document.new, title: "Charte").recordable.update!(body: "<div>Les règles</div>")

    get download_vault_path(@vault)
    perform_enqueued_jobs

    assert @vault.recordable.reload.archive.attached?
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid='vault-archive-download']", 1
    assert_select "[data-testid='vault-archive-preparing']", 0
  end

  test "le coffre s'abonne au flux qui fera cesser l'attente" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    # #804 — la page porte DEUX abonnements depuis que la sidebar Hey! est en
    # temps réel : compter les balises ne dit plus rien. On vérifie celle qui
    # nous intéresse, par son nom de flux — c'est ce que le test voulait dire.
    stream = Turbo::StreamsChannel.signed_stream_name([ @vault, :archive ])
    assert_select "turbo-cable-stream-source[signed-stream-name=?]", stream
  end

  # Le 404 de la revue : le blob est attaché, mais son fichier n'est plus là.
  # `archive.attached?` répond « oui » et le lien mène dans le vide.
  test "un blob absent du disque explique et propose de reconstruire, sans lien mort" do
    get download_vault_path(@vault)
    perform_enqueued_jobs
    folder = @vault.recordable.reload
    assert folder.archive.attached?

    folder.archive.blob.service.delete(folder.archive.blob.key)

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid='vault-archive-missing']", 1
    assert_select "[data-testid='vault-archive-rebuild']", 1
    assert_select "[data-testid='vault-archive-download']", 0, "un lien ici répondrait 404"
  end

  test "les trois états du modèle s'excluent" do
    folder = @vault.recordable
    assert_not folder.archive_ready?
    assert_not folder.archive_missing?
    assert_not folder.archive_preparing?

    folder.update!(archive_requested_at: Time.current)
    assert folder.archive_preparing?

    get download_vault_path(@vault)
    perform_enqueued_jobs
    folder.reload
    assert folder.archive_ready?
    assert_not folder.archive_preparing?, "une archive prête n'est plus en préparation"
  end

  # Redemander une archive ne doit pas laisser l'ancienne se faire passer pour la
  # nouvelle pendant toute la reconstruction.
  test "redemander l'archive retire la précédente et redit l'attente" do
    get download_vault_path(@vault)
    perform_enqueued_jobs
    assert @vault.recordable.reload.archive_ready?

    get download_vault_path(@vault)
    assert_not @vault.recordable.reload.archive.attached?
    # La racine d'un coffre mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_select "[data-testid='vault-archive-preparing']", 1
  end

  # ── Le job lui-même (la logique de construction est bonne : on la verrouille) ─

  test "l'archive est récursive et dé-duplique les noms en collision" do
    folder = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                recordable: Vault.new, title: "Archives")
    Recording.compose!(bucket: @project, creator: @user, parent: folder,
                       recordable: Document.new, title: "Note").recordable.update!(body: "<div>dedans</div>")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: Document.new, title: "Note").recordable.update!(body: "<div>dehors</div>")
    upload = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                recordable: Upload.new, title: "avatar.png")
    upload.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                                  filename: "avatar.png", content_type: "image/png")

    get download_vault_path(@vault)
    perform_enqueued_jobs

    entries = archive_entries(@vault.recordable.reload.archive)
    assert_includes entries, "Archives/Note.html", "le sous-dossier doit être descendu"
    assert_includes entries, "Note.html"
    assert_includes entries, "avatar.png"
  end

  test "un fichier dont le blob a disparu ne fait pas échouer l'archive" do
    upload = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                recordable: Upload.new, title: "perdu.png")
    upload.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                                  filename: "perdu.png", content_type: "image/png")
    blob = upload.recordable.file.blob
    blob.service.delete(blob.key)

    get download_vault_path(@vault)
    # Seulement le job sous test : `perform_enqueued_jobs` nu lancerait aussi
    # l'`ActiveStorage::AnalyzeJob` du fichier qu'on vient d'effacer, et c'est LUI
    # qui lèverait — on testerait alors ActiveStorage, pas la robustesse du zip.
    perform_enqueued_jobs(only: VaultZipJob)

    assert @vault.recordable.reload.archive.attached?, "l'archive doit se construire malgré le fichier manquant"
  end

  private
    def archive_entries(archive)
      names = []
      Zip::File.open_buffer(StringIO.new(archive.download)) do |zip|
        zip.each { |entry| names << entry.name }
      end
      names
    end
end
