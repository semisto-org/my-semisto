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

    assert_equal [ "À jeter" ], corbeille_api["elements"].map { _1["title"] }

    patch restore_recording_path(@message)
    assert_equal "active", @message.reload.status
  end

  # La page v1 est portée en React : l'adresse redirige, la lecture vit dans l'API.
  test "les pages v1 de la corbeille et des archives redirigent vers l'app React" do
    get trash_project_path(@project)
    assert_redirected_to "/app/projets/#{@project.id}/corbeille"
    get archived_project_path(@project)
    assert_redirected_to "/app/projets/#{@project.id}/elements-archives"
  end

  def corbeille_api
    get "/api/v1/my/projects/#{@project.id}/trash"
    assert_response :success
    JSON.parse(response.body)["project_trash"]
  end

  def archives_api
    get "/api/v1/my/projects/#{@project.id}/archived"
    assert_response :success
    JSON.parse(response.body)["project_archived"]
  end

  # 1133 — archiver (distinct de la corbeille) + vue des archivés + restauration.
  test "archive a recording, see it in the project archive, then restore it" do
    # Le bouton « Archiver » de la page du message est celui de l'app React (#293) : `Message.test.tsx`
    # (gestes du message), et `api_my_project_message_write_test` pour l'archivage par la spine.

    patch archive_recording_path(@message)
    assert_equal "archived", @message.reload.status

    # Il apparaît dans la vue « Archivés » (pas dans la corbeille).
    assert_equal [ "À jeter" ], archives_api["elements"].map { _1["title"] }
    assert_empty corbeille_api["elements"]

    # Restauration → actif + archived_at nettoyé.
    patch restore_recording_path(@message)
    assert_equal "active", @message.reload.status
    assert_nil @message.archived_at
  end

  # #251 — la page projet lie « Archivés » (page auparavant orpheline).
  test "the project menu links to the Archivés page" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "a[href=?][data-testid=project-archived-link]", archived_project_path(@project)
  end

  # Les états vides sont dits par l'écran React ; l'API rend des listes vides et
  # l'échéance de la purge (annoncée à l'écran : un filet qui expire doit le dire).
  test "la corbeille et les archives vides sont des listes vides, avec l'échéance de la purge" do
    assert_empty archives_api["elements"]
    vide = corbeille_api
    assert_empty vide["elements"]
    assert_equal TrashPurgeJob::RETENTION.in_days.to_i, vide["retention_jours"]
  end
end
