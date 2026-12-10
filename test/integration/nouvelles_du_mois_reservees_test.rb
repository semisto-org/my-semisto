require "test_helper"

# « Nouvelles du mois » réservée aux admins du hub (Michael, 2026-11-02). Le QG
# est ouvert à toute l'équipe ; poser cette catégorie, c'est publier pour TOUS
# les membres (accueil + e-mail). Un membre de l'équipe ne la voit donc pas dans
# le composeur, et le modèle la refuse si on la force (écran ou API). Un admin la
# voit, avec un callout qui dit à quoi elle sert.
class NouvellesDuMoisReserveesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)   # admin de wallonie
    @membre = users(:two)  # membre de wallonie
    @qg = @hub.ensure_hq!(@admin)
    @board = (@qg.tools.find_by(kind: "message_board") ||
              @qg.install_tool!(kind: "message_board", name: "Fil", creator: @admin)).root_recording
    @nouvelles = MessageCategory.find_by(bucket: @qg, name: "Nouvelles du mois") ||
                 MessageCategory.append(@qg, name: "Nouvelles du mois")
    @annonce = MessageCategory.find_by(bucket: @qg, name: "Annonce") || MessageCategory.append(@qg, name: "Annonce")
  end

  def auth_for(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "le modèle refuse la catégorie à un membre, l'accepte d'un admin" do
    assert_raises(Message::CategoryReserved) do
      Message.post!(@board, creator: @membre, title: "Pas moi", body: "<p>x</p>", category_id: @nouvelles.id, notify: "none")
    end
    assert_equal 0, Recording.where(bucket: @qg, recordable_type: "Message").joins("JOIN messages m ON m.id = recordings.recordable_id")
                             .where("m.message_category_id = ?", @nouvelles.id).count

    recording = Message.post!(@board, creator: @admin, title: "Octobre", body: "<p>x</p>", category_id: @nouvelles.id, notify: "none")
    assert_equal @nouvelles, recording.recordable.message_category
  end

  test "un membre ne range pas un message dans les nouvelles en le corrigeant, mais garde celle qu'il a" do
    recording = Message.post!(@board, creator: @membre, title: "Annonce", body: "<p>x</p>", category_id: @annonce.id, notify: "none")
    assert_raises(Message::CategoryReserved) do
      recording.recordable.revise!(actor: @membre, attrs: { message_category_id: @nouvelles.id })
    end
    assert_equal @annonce, recording.recordable.reload.message_category

    news = Message.post!(@board, creator: @admin, title: "Octobre", body: "<p>x</p>", category_id: @nouvelles.id, notify: "none")
    news.recordable.revise!(actor: @membre, attrs: { body: "<p>coquille</p>", message_category_id: @nouvelles.id })
    assert_equal @nouvelles, news.recordable.reload.message_category
  end

  test "ailleurs qu'au QG, la catégorie du même nom reste libre" do
    projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)
    projet.project_memberships.create!(user: @membre)
    board = projet.install_tool!(kind: "message_board", name: "Fil", creator: @admin).root_recording
    cat = MessageCategory.append(projet, name: "Nouvelles du mois")
    recording = Message.post!(board, creator: @membre, title: "Interne", body: "<p>x</p>", category_id: cat.id, notify: "none")
    assert_equal cat, recording.recordable.message_category
  end

  test "un brouillon de membre perd la catégorie, celui d'un admin la garde" do
    brouillon = @membre.drafts.new(hub: @hub, title: "B", body: "x", message_board_recording: @board)
    brouillon.apply_composer_choices(category_id: @nouvelles.id)
    assert_nil brouillon.message_category

    brouillon = @admin.drafts.new(hub: @hub, title: "B", body: "x", message_board_recording: @board)
    brouillon.apply_composer_choices(category_id: @nouvelles.id)
    assert_equal @nouvelles, brouillon.message_category
  end

  test "l'API répond 403 news_admins_only à un membre" do
    post "/api/v1/message_boards/#{@board.id}/messages",
         params: { title: "Pas moi", body: "<p>x</p>", message_category_id: @nouvelles.id }, headers: auth_for(@membre), as: :json
    assert_response :forbidden
    assert_equal "news_admins_only", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/message_boards/#{@board.id}/messages",
         params: { title: "Octobre", body: "<p>x</p>", message_category_id: @nouvelles.id }, headers: auth_for(@admin), as: :json
    assert_response :created
  end

  # Le composeur est celui de l'app React (#293) : il lit les catégories proposées de l'API (`news` marque
  # « Nouvelles du mois »), et son bandeau « Une nouvelle pour tous les membres » est prouvé par le vitest
  # `MessageEcrire.test.tsx`.
  def categories_proposees
    get "/api/v1/my/projects/#{@qg.id}/messages/new"
    assert_response :success
    JSON.parse(response.body).dig("message_composer", "categories")
  end

  test "le composeur ne propose pas la catégorie à un membre" do
    connecter(@membre)
    categories = categories_proposees
    assert_includes categories.map { _1["id"] }, @annonce.id
    assert_not_includes categories.map { _1["id"] }, @nouvelles.id
    assert categories.none? { _1["news"] }

    post message_board_messages_path(@board), params: { message: { title: "Forcé", body: "<p>x</p>", message_category_id: @nouvelles.id } }
    assert_redirected_to new_message_board_message_path(@board)
    assert_equal I18n.t("flash.messages.news_admins_only"), flash[:alert]
  end

  test "le composeur propose la catégorie à un admin, marquée `news` pour son bandeau" do
    connecter(@admin)
    categories = categories_proposees
    assert_equal [ true ], categories.select { _1["id"] == @nouvelles.id }.map { _1["news"] }
    assert_equal [ false ], categories.select { _1["id"] == @annonce.id }.map { _1["news"] }
  end
end
