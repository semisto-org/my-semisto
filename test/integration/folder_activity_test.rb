require "test_helper"

# H5 (article 1159) : « l'activité du dossier seul ». La page dossier (écran React,
# lue par `GET /api/v1/my/folders/:id`) répond à « que s'est-il passé ICI ? » sans le
# bruit du reste du hub : les événements des seuls projets du dossier VISIBLES par la
# personne.
class FolderActivityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @folder = @hub.folders.create!(name: "Chantiers 2026")

    @inside = project_with_event(name: "Haie dedans", folder: @folder, access: "all_access", hours_ago: 1)
    @outside = project_with_event(name: "Mare dehors", folder: nil, access: "all_access", hours_ago: 2)
  end

  test "l'activité du dossier ne compte que ses projets" do
    get "/api/v1/my/folders/#{@folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success

    # Un événement DANS le dossier, un DEHORS : le fil du dossier n'en montre qu'un.
    assert_equal 1, JSON.parse(response.body).dig("my_folder", "activity").size
  end

  # La règle qui ne se négocie pas : un projet `invite_only` du dossier dont on
  # n'est pas membre ne fuit RIEN dans le fil. La sonde est un MEMBRE NON-ADMIN
  # (users(:two)) : users(:one) est admin du hub dans les fixtures, et un admin
  # voit tout.
  test "l'activité d'un projet invisible du dossier ne fuit pas" do
    project_with_event(name: "Secret dedans", folder: @folder, access: "invite_only",
                       creator: @user, hours_ago: 3)

    sign_in_as users(:two)
    get "/api/v1/my/folders/#{@folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success

    assert_equal 1, JSON.parse(response.body).dig("my_folder", "activity").size
    assert_no_match "Secret dedans", response.body
  end

  # ISC-883 (#1031) : le fil du compte a quitté l'accueil, mais le partial partagé
  # `shared/_activity_feed` vit toujours (la fiche de conception le rend).
  test "le fil du compte a quitté l'accueil, sans emporter le partial partagé" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=home-activity]", 0,
      "l'accueil ne rend plus le fil du compte (ISC-883)"

    plan = Project.create!(hub: @hub, name: "Plan", kind: "design", creator: @user)
    plan.project_memberships.create!(user: @user)
    get conception_tool_path(plan, creator: @user)
    assert_response :success
    assert_select "[data-testid=design-activity-feed]", 1
  end

  private

  def project_with_event(name:, folder:, access:, hours_ago:, creator: @user)
    project = Project.create!(hub: @hub, name: name, kind: "circle", access: access,
                              creator: creator, folder: folder)
    project.install_tool!(kind: "message_board", creator: creator)
    target = project.tools.find_by(kind: "message_board").root_recording.recordable
    Event.create!(actor: creator, bucket: project, target: target,
                  action: "updated", created_at: hours_ago.hours.ago)
    project
  end
end
