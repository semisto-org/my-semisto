require "test_helper"

# ISC-158 / #250 — « Télécharger ce dossier » : la requête enfile le job (async) et
# répond tout de suite ; le coffre expose la porte d'entrée ; isolation hub stricte.
class VaultDownloadWebTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  test "GET download enqueues the zip job and redirects with a flash" do
    assert_enqueued_with(job: VaultZipJob) do
      get download_vault_path(@vault)
    end
    assert_redirected_to vault_path(@vault)
    assert_equal I18n.t("flash.vaults.archive_preparing"), flash[:notice]
  end

  test "the vault page exposes the Télécharger ce dossier entry" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "a[href=?][data-testid=vault-download-folder]", download_vault_path(@vault, ancienne: 1)
  end

  test "once the archive is attached, the vault shows the download link" do
    @vault.recordable.archive.attach(io: StringIO.new("zip"), filename: "Docs.zip", content_type: "application/zip")
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-archive-download]"
  end

  test "downloading a vault from another hub is 404 (hub isolation)" do
    other = Project.create!(hub: hubs(:catalunya), name: "Altre", kind: "circle", creator: @user)
    other_vault = other.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording

    get download_vault_path(other_vault)
    assert_response :not_found
  end
end
