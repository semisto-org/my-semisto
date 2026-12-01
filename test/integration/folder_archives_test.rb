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
    @actif = projet("Actif dedans", folder: @folder)
    @range = projet("Range dedans", folder: @folder)
    @range.update!(status: "archived")
    @range_ailleurs = projet("Range ailleurs", folder: nil)
    @range_ailleurs.update!(status: "archived")
  end

  test "la page dossier mène à ses archivés, seulement quand il y en a" do
    get folder_path(@folder)
    assert_select "[data-testid=folder-archived-link]", 1

    @range.update!(status: "active")
    get folder_path(@folder)
    assert_select "[data-testid=folder-archived-link]", 0
  end

  test "la page des archivés filtrée par dossier ne montre que les siens" do
    get archives_projects_path(folder_id: @folder.id)
    assert_response :success

    assert_select "[data-testid=archived-project-row]", 1
    # Le fil d'Ariane dit le dossier — un lien vers sa page, pas du texte accentué.
    assert_select "nav a[href=?]", folder_path(@folder), 1
  end

  test "un folder_id d'un autre hub est un 404" do
    autre = hubs(:catalunya).folders.create!(name: "Ailleurs")

    get archives_projects_path(folder_id: autre.id)
    assert_response :not_found
  end

  private

  def projet(nom, folder:)
    Project.create!(hub: @hub, name: nom, kind: "circle", access: "all_access",
                    creator: @user, folder: folder)
  end
end
