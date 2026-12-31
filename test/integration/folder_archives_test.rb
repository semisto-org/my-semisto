require "test_helper"

# Les archivés d'un dossier restent joignables DEPUIS le dossier (demande
# Michael, 2026-08-05) : même motif que l'accueil — un lien discret, seulement
# quand il mène quelque part — vers la page des archivés filtrée par dossier.
class FolderArchivesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @folder = @hub.folders.create!(name: "Designs clients")
    @active = project("Actif dedans", folder: @folder)
    @range = project("Range dedans", folder: @folder)
    @range.update!(status: "archived")
    @filed_elsewhere = project("Range ailleurs", folder: nil)
    @filed_elsewhere.update!(status: "archived")
  end

  test "la page dossier annonce ses archivés, seulement quand il y en a" do
    get "/api/v1/my/folders/#{@folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal 1, JSON.parse(response.body).dig("my_folder", "archives_total")

    @range.update!(status: "active")
    get "/api/v1/my/folders/#{@folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal 0, JSON.parse(response.body).dig("my_folder", "archives_total")
  end

  test "la page des archivés filtrée par dossier ne montre que les siens" do
    get archives_projects_path(folder_id: @folder.id)
    assert_redirected_to "/app/projects/archives?folder=#{@folder.id}"

    get "/api/v1/my/project_archives", params: { folder_id: @folder.id }
    assert_response :success
    body = JSON.parse(response.body)["project_archives"]
    assert_equal 1, body["archives"].size
    assert_equal @folder.id, body["folder"]["id"]
  end

  test "un folder_id d'un autre hub est un 404" do
    other = hubs(:catalunya).folders.create!(name: "Ailleurs")

    get archives_projects_path(folder_id: other.id)
    assert_response :not_found
    get "/api/v1/my/project_archives", params: { folder_id: other.id }
    assert_response :not_found
  end

  private

  def project(name, folder:)
    Project.create!(hub: @hub, name: name, kind: "circle", access: "all_access",
                    creator: @user, folder: folder)
  end
end
