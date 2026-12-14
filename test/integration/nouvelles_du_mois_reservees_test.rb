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
                 MessageCategory.append(@qg, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    @annonce = MessageCategory.find_by(bucket: @qg, name: "Annonce") || MessageCategory.append(@qg, { name: "Annonce" }, by: MessageCategory::SYSTEME)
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
    cat = MessageCategory.append(projet, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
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

  # ── « Modifier les catégories… » : la réserve vaut aussi pour le référentiel (règle #1807). ──
  # Un membre du QG écrit les catégories, mais ni ne pose le nom réservé, ni ne touche à la catégorie.

  def categories_api = "/api/v1/message_boards/#{@board.id}/categories"

  def refuse_reserve!
    assert_response :forbidden
    assert_equal "category_reserved", JSON.parse(response.body).dig("error", "code")
  end

  test "API : un membre ne crée pas « Nouvelles du mois » au QG, un admin si" do
    @nouvelles.discard!(by: MessageCategory::SYSTEME)
    post categories_api, params: { name: "Nouvelles du mois", emoji: "📰" }, headers: auth_for(@membre), as: :json
    refuse_reserve!
    assert_nil MessageCategory.find_by(bucket: @qg, name: "Nouvelles du mois")

    post categories_api, params: { name: "Nouvelles du mois", emoji: "📰" }, headers: auth_for(@admin), as: :json
    assert_response :created
    assert MessageCategory.exists?(bucket: @qg, name: "Nouvelles du mois")
  end

  test "API : un membre ne renomme pas une catégorie en « Nouvelles du mois », un admin si" do
    @nouvelles.discard!(by: MessageCategory::SYSTEME)
    patch "#{categories_api}/#{@annonce.id}", params: { name: "Nouvelles du mois" }, headers: auth_for(@membre), as: :json
    refuse_reserve!
    assert_equal "Annonce", @annonce.reload.name

    patch "#{categories_api}/#{@annonce.id}", params: { name: "nouvelles du mois" }, headers: auth_for(@membre), as: :json
    refuse_reserve!

    patch "#{categories_api}/#{@annonce.id}", params: { name: "Nouvelles du mois" }, headers: auth_for(@admin), as: :json
    assert_response :success
    assert_equal "Nouvelles du mois", @annonce.reload.name
  end

  test "API : un membre ne renomme ni ne supprime « Nouvelles du mois », un admin si" do
    patch "#{categories_api}/#{@nouvelles.id}", params: { name: "Autre chose" }, headers: auth_for(@membre), as: :json
    refuse_reserve!
    delete "#{categories_api}/#{@nouvelles.id}", headers: auth_for(@membre), as: :json
    refuse_reserve!
    assert_equal "Nouvelles du mois", @nouvelles.reload.name

    patch "#{categories_api}/#{@nouvelles.id}", params: { name: "Nouvelles du trimestre" }, headers: auth_for(@admin), as: :json
    assert_response :success
    delete "#{categories_api}/#{@nouvelles.id}", headers: auth_for(@admin), as: :json
    assert_response :no_content
    assert_not MessageCategory.exists?(@nouvelles.id)
  end

  test "API : une catégorie ordinaire du QG reste ouverte à un membre" do
    patch "#{categories_api}/#{@annonce.id}", params: { name: "Avis" }, headers: auth_for(@membre), as: :json
    assert_response :success
    delete "#{categories_api}/#{@annonce.id}", headers: auth_for(@membre), as: :json
    assert_response :no_content
  end

  test "écran v1 : mêmes refus pour un membre, avec le message de la réserve" do
    connecter(@membre)
    patch message_board_category_path(@board, @nouvelles), params: { message_category: { name: "Autre chose" } }
    assert_redirected_to message_board_categories_path(@board)
    assert_equal I18n.t("flash.message_categories.reserved"), flash[:alert]
    delete message_board_category_path(@board, @nouvelles)
    assert_equal I18n.t("flash.message_categories.reserved"), flash[:alert]
    patch message_board_category_path(@board, @annonce), params: { message_category: { name: "Nouvelles du mois" } }
    assert_equal I18n.t("flash.message_categories.reserved"), flash[:alert]
    assert_equal [ "Nouvelles du mois", "Annonce" ].sort, MessageCategory.where(id: [ @nouvelles.id, @annonce.id ]).pluck(:name).sort

    @nouvelles.discard!(by: MessageCategory::SYSTEME)
    post message_board_categories_path(@board), params: { message_category: { name: "Nouvelles du mois" } }
    assert_equal I18n.t("flash.message_categories.reserved"), flash[:alert]
    assert_nil MessageCategory.find_by(bucket: @qg, name: "Nouvelles du mois")
  end

  test "modèle : la garde exige l'acteur et laisse passer un projet ordinaire" do
    assert_raises(MessageCategory::Reserved) { @annonce.rename({ name: "Nouvelles du mois" }, by: @membre) }
    assert_raises(MessageCategory::Reserved) { @nouvelles.discard!(by: @membre) }
    assert_raises(ArgumentError) { @annonce.discard! }

    projet = Project.create!(hub: @hub, name: "Verger sud", kind: "circle", creator: @admin)
    libre = MessageCategory.append(projet, { name: "Nouvelles du mois" }, by: @membre)
    assert libre.persisted?
    assert libre.rename({ name: "Autre" }, by: @membre)
    libre.discard!(by: @membre)
  end
end
