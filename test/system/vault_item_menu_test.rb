require "application_system_test_case"

# #816 — le ••• complet d'une ligne de coffre, et le renommage en place d'un
# fichier. Source des captures jointes à la PR.
class VaultItemMenuTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    Project.create!(hub: @hub, name: "Cursus 2027", kind: "circle", creator: @user, access: "all_access")
       .project_memberships.find_or_create_by!(user: @user)

    @vault = @project.install_tool!(kind: "vault", creator: @user).root_recording
    # Un fichier TEXTE et non un faux PDF : déclarer « application/pdf » avec des
    # octets qui n'en sont pas fait échouer le générateur d'aperçu d'ActiveStorage
    # (poppler), et c'est la fixture qui est fausse, pas la page.
    @upload = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                 recordable: Upload.new(caption: "Scan brut"), title: "scan0007.txt")
    @upload.recordable.file.attach(io: StringIO.new("des octets"), filename: "scan0007.txt",
                                   content_type: "text/plain")
    sign_in_as @user
  end

  test "le ••• d'une ligne ouvre les gestes de la spine" do
    visit vault_path(@vault, ancienne: 1)
    within "[data-testid=vault-item]", match: :first do
      js_click "[data-testid=overflow-trigger]"
    end

    assert_selector "[data-testid=item-open]", visible: true
    assert_selector "[data-testid=spine-archive]", visible: true
    assert_selector "[data-testid=spine-move]", visible: true
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "816-menu-de-ligne-desktop.png").to_s)
  end

  test "renommer un fichier depuis sa page, en place" do
    visit upload_path(@upload, ancienne: 1)
    assert_selector "h1", text: "scan0007.txt"

    # Le formulaire vit dans un `<details>` : on l'ouvre comme un humain.
    page.execute_script("document.querySelector('[data-testid=upload-edit]').open = true")
    assert_selector "[data-testid=upload-edit-form]", visible: true
    js_fill "upload_title", "Plan cadastral 2027"
    js_fill "upload_caption", "Reçu du géomètre"
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "816-renommer-un-fichier-desktop.png").to_s)
    js_submit "[data-testid=upload-edit-submit]"

    assert_selector "h1", text: "Plan cadastral 2027"
    @upload.reload
    assert_equal "Plan cadastral 2027", @upload.title
    assert_equal "Reçu du géomètre", @upload.recordable.caption
  end
end
