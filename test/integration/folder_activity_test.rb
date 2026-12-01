require "test_helper"

# H5 (article 1159) — « l'activité du dossier seul ». La page dossier répond à
# « que s'est-il passé ICI ? » sans le bruit du reste du hub : le fil de
# l'accueil, scopé aux projets du dossier, rendu par le MÊME partial
# (`shared/_activity_feed`) — une seule écriture du rendu d'activité.
class FolderActivityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @folder = @hub.folders.create!(name: "Chantiers 2026")

    @dedans = project_with_event(name: "Haie dedans", folder: @folder, access: "all_access", hours_ago: 1)
    @dehors = project_with_event(name: "Mare dehors", folder: nil, access: "all_access", hours_ago: 2)
  end

  test "la page dossier montre l'activité de ses seuls projets" do
    get folder_path(@folder)
    assert_response :success

    # Un événement DANS le dossier, un DEHORS : le fil du dossier n'en montre qu'un.
    assert_select "[data-testid=folder-activity] [data-testid=activity-row]", 1
  end

  # La règle qui ne se négocie pas : un projet `invite_only` du dossier dont on
  # n'est pas membre ne fuit RIEN dans le fil — pas même un titre. La sonde est
  # un MEMBRE NON-ADMIN (users(:two)) : users(:one) est admin du hub dans les
  # fixtures, et un admin voit tout — ce test à sa place serait toujours vert.
  test "l'activité d'un projet invisible du dossier ne fuit pas" do
    project_with_event(name: "Secret dedans", folder: @folder, access: "invite_only",
                       creator: @user, hours_ago: 3)

    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get folder_path(@folder)
    assert_response :success

    assert_select "[data-testid=folder-activity] [data-testid=activity-row]", 1
  end

  # ISC-883 (#1031, décision Michael 2026-09-02) — CE BANC A CHANGÉ DE SENS,
  # parce que l'écran a changé.
  #
  # Il gardait que l'extraction du partial (H5) n'avait rien retiré à l'accueil :
  # ses deux projets visibles y gardaient leurs deux événements. L'accueil ne
  # rend PLUS ce fil du tout — on l'atteint par le lien « Activité » de
  # l'en-tête. Ce qu'il faut continuer de garder, c'est l'autre moitié de H5 :
  # `shared/_activity_feed` est TOUJOURS une écriture unique et partagée, et il
  # n'est pas mort avec la colonne qui le portait. La page de dossier ci-dessus
  # le prouve en positif ; celui-ci le prouve en négatif.
  test "le fil du compte a quitté l'accueil, sans emporter le partial partagé" do
    get root_path
    assert_response :success
    assert_select "[data-testid=home-activity]", 0,
      "l'accueil ne rend plus le fil du compte (ISC-883)"

    get folder_path(@folder)
    assert_response :success
    assert_select "[data-testid=folder-activity] [data-testid=activity-row]", 1,
      "le partial partagé vit toujours, rendu par la page d'un dossier"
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
