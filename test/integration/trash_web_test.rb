require "test_helper"

class TrashWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "À jeter")
  end

  test "trash a recording then restore it from the project trash" do
    patch trash_recording_path(@message)
    assert_equal "trashed", @message.reload.status

    get trash_project_path(@project)
    assert_response :success
    assert_match "À jeter", response.body

    patch restore_recording_path(@message)
    assert_equal "active", @message.reload.status
  end

  # 1133 — archiver (distinct de la corbeille) + vue des archivés + restauration.
  test "archive a recording, see it in the project archive, then restore it" do
    # Le message expose un bouton Archiver.
    get message_path(@message)
    assert_select "[data-testid=spine-archive]", 1

    patch archive_recording_path(@message)
    assert_equal "archived", @message.reload.status

    # Il apparaît dans la vue « Archivés » (pas dans la corbeille).
    get archived_project_path(@project)
    assert_response :success
    assert_select "[data-testid=archived-item]", 1
    assert_match "À jeter", response.body
    get trash_project_path(@project)
    assert_no_match(/À jeter/, response.body)

    # Restauration → actif + archived_at nettoyé.
    patch restore_recording_path(@message)
    assert_equal "active", @message.reload.status
    assert_nil @message.archived_at
  end

  # #251 — la page projet lie « Archivés » (page auparavant orpheline).
  test "the project menu links to the Archivés page" do
    get project_path(@project)
    assert_response :success
    assert_select "a[href=?][data-testid=project-archived-link]", archived_project_path(@project)
  end

  # #251 — état vide enrichi d'une phrase de contexte FR sur Archivés.
  test "the empty archived page shows a context hint" do
    get archived_project_path(@project)
    assert_response :success
    assert_match I18n.t("ui.archived_empty"), response.body
    assert_match I18n.t("ui.archived_empty_hint"), response.body
  end

  # #251 — état vide enrichi sur la Corbeille (sans chiffre : aucune règle de purge en code).
  test "the empty trash page shows a context hint" do
    get trash_project_path(@project)
    assert_response :success
    assert_match I18n.t("ui.corbeille_vide_hint"), response.body
  end
end
