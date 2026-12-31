require "application_system_test_case"

# #817 — corriger une URL fautive au navigateur, et voir la pastille du service
# suivre. Source de la capture jointe à la PR.
class CloudLinkEditTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    @vault = @project.install_tool!(kind: "vault", creator: @user).root_recording
    @link = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                               recordable: CloudLink.new(url: "https://exemple.test/faute"),
                               title: "Tableur de suivi")
    # « Modifier » vit dans l'app React ; la v1 garde les notes à pièce non-fichier
    # (filet horizontal), qui exercent ici le formulaire Hotwire.
    @link.recordable.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @link.recordable).update_all(
      body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>)
    )
    sign_in_as @user
  end

  test "corriger l'URL d'un lien fait apparaître la pastille de son service" do
    visit vault_path(@vault, ancienne: 1)
    assert_no_selector "[data-testid=cloud-service-badge]"

    visit edit_cloud_link_path(@link)
    assert_selector "[data-testid=cloud-link-form]"
    js_fill "cloud_link_url", "https://drive.google.com/file/d/correct"
    js_fill "cloud_link_title", "Tableur de suivi 2027"
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "817-editer-un-lien-cloud-desktop.png").to_s)
    js_submit "[data-testid=cloud-link-submit]"

    # L'enregistrement ramène à la page du lien, qui est celle de l'app React.
    assert_current_path %r{/app/projects/\d+/documents/link/\d+}, wait: SERVER_WAIT
    assert_selector "h1", text: "Tableur de suivi 2027", wait: SERVER_WAIT

    # Et la pastille suit jusque dans la liste du coffre.
    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=cloud-service-badge]"
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "817-pastille-service-coffre-desktop.png").to_s)

    assert_equal "google_drive", @link.reload.recordable.effective_service
  end
end
