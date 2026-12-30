require "test_helper"

class BookmarksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "À garder")
  end

  test "toggle a bookmark and see it in My Bookmarks" do
    assert_difference -> { Bookmark.count }, 1 do
      post bookmarks_path(recording_id: @message.id)
    end
    get my_bookmarks_path(ancienne: 1)
    assert_response :success
    assert_match "À garder", response.body

    assert_difference -> { Bookmark.count }, -1 do
      post bookmarks_path(recording_id: @message.id)
    end
  end

  # #1040, resté sur CETTE page après avoir été corrigé ailleurs : la ligne
  # menait au PROJET du signet, pas à l'élément signé. Un signet posé sur un
  # message ramenait à la page du projet, où il faut retrouver le message à la
  # main — ce qui vide le geste de sa fonction. Le panneau de la My Bar, lui,
  # pointait déjà l'élément : la page et son panneau disaient deux choses
  # différentes du même signet.
  #
  # L'assertion vise la DESTINATION, pas la présence du lien : c'est le piège
  # qui a laissé passer le défaut, et celui qui a laissé passer deux tests
  # menteurs cette nuit sur la My Bar.
  test "la ligne d'un signet mène à l'élément signé, pas à son projet" do
    post bookmarks_path(recording_id: @message.id)

    get my_bookmarks_path(ancienne: 1)
    assert_response :success
    lien = css_select("[data-testid=bookmark-row] a").first
    assert lien, "la ligne doit porter un lien"
    assert_not_equal project_path(@message.bucket), lien["href"],
      "mener au projet, c'est perdre ce que le signet désignait"

    # On SUIT le lien : une destination qui a la bonne forme mais ne mène nulle
    # part serait exactement le genre de preuve creuse qui a laissé passer deux
    # tests menteurs cette nuit sur la My Bar.
    # La page d'un message est celle de l'app React (#293) : le lien v1 y mène, pas au projet.
    get lien["href"]
    assert_redirected_to "/app/projects/#{@message.bucket_id}/messages/#{@message.id}"
  end

  # 1108 — retrait ✕ directement depuis la tray My Bookmarks.
  test "la tray My Bookmarks expose un retrait ✕ par item, qui dé-bookmarke" do
    post bookmarks_path(recording_id: @message.id) # bookmark

    get my_bookmarks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=bookmark-row]", 1
    assert_select "[data-testid=bookmark-remove]", 1

    # Le ✕ re-poste vers bookmarks_path (toggle off).
    assert_difference -> { Bookmark.count }, -1 do
      post bookmarks_path(recording_id: @message.id)
    end
    get my_bookmarks_path(ancienne: 1)
    assert_no_match(/data-testid="bookmark-row"/, response.body)
  end
end
