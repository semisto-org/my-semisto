require "test_helper"

# ISC-401/407/408 — les trois surfaces nées pour terranova-cli : recherche
# globale, lignes de chat, notifications. Chacune avec son anti d'isolation.
class ApiSearchChatNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli-test")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Paillage collectif", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Commander le paillage")
  end

  # ── ISC-407 — recherche ──

  test "search trouve recordings et projets, même index que l'écran" do
    get "/api/v1/search?q=paillage", headers: @auth
    assert_response :success
    out = JSON.parse(response.body)
    assert(out["recordings"].any? { |r| r["title"] == "Commander le paillage" })
    assert(out["projects"].any? { |p| p["name"] == "Paillage collectif" })
  end

  test "search exige q et n'expose jamais un autre hub" do
    get "/api/v1/search", headers: @auth
    assert_response :unprocessable_content

    autre = Project.create!(hub: hubs(:catalunya), name: "Paillatge", kind: "circle", creator: @user)
    board = autre.install_tool!(kind: "message_board", name: "A", creator: @user).root_recording
    Recording.compose!(bucket: autre, creator: @user, parent: board, recordable: Message.new, title: "Paillage catalan")
    get "/api/v1/search?q=paillage", headers: @auth
    assert_no_match(/catalan/, response.body)
    assert_no_match(/Paillatge/, response.body)
  end

  # ── ISC-401 — chat ──

  test "les lignes d'un Campfire se lisent et se postent, signées du porteur" do
    campfire = @project.install_tool!(kind: "campfire", name: "Feu", creator: @user).root_recording
    post "/api/v1/recordings/#{campfire.id}/lines", params: { body: "Bonjour du CLI" }, headers: @auth
    assert_response :created
    line = JSON.parse(response.body)["line"]
    assert_equal "Bonjour du CLI", line["body"]
    assert_equal @user.display_name, line["author"]

    get "/api/v1/recordings/#{campfire.id}/lines", headers: @auth
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["lines"].size
  end

  # #799 — on n'ÉDITE que sa propre ligne ; un admin de hub peut la SUPPRIMER.
  # L'API lit les MÊMES prédicats que l'écran (`editable_by?`/`destroyable_by?`) :
  # ce test le prouve, sinon on aurait ouvert un droit dans l'UI et laissé l'API
  # à l'ancienne règle. `@user` est admin de wallonie (fixture `one_wallonie`).
  test "#799 — on n'édite que SA propre ligne ; un admin de hub peut supprimer celle d'un autre" do
    campfire = @project.install_tool!(kind: "campfire", name: "Feu", creator: @user).root_recording
    autre = users(:two)
    @project.project_memberships.create!(user: autre)
    ligne = campfire.recordable.lines.create!(creator: autre, body: "à moi")

    patch "/api/v1/recordings/#{campfire.id}/lines/#{ligne.id}", params: { body: "piraté" }, headers: @auth
    assert_response :forbidden
    assert_equal "à moi", ligne.reload.body

    delete "/api/v1/recordings/#{campfire.id}/lines/#{ligne.id}", headers: @auth
    assert_response :no_content
    assert_not CampfireLine.exists?(ligne.id)
  end

  # Et le refus, pour qui n'est pas admin : un membre ordinaire ne touche pas la
  # ligne d'un autre, par l'API pas plus que par l'écran.
  test "#799 — par l'API, un membre ordinaire ne supprime pas la ligne d'un autre" do
    campfire = @project.install_tool!(kind: "campfire", name: "Feu", creator: @user).root_recording
    autre = users(:two)
    membre = User.create!(email_address: "membre-api-799@terranova.test", full_name: "Mia Membre",
                          kind: "human", password: "password")
    Membership.create!(user: membre, hub: @hub, role: "member")
    [ autre, membre ].each { |u| @project.project_memberships.create!(user: u) }
    ligne = campfire.recordable.lines.create!(creator: autre, body: "à moi")

    jeton = ApiToken.create!(user: membre, hub: @hub, name: "cli-membre")
    entetes = { "Authorization" => "Bearer #{jeton.raw_token}" }

    delete "/api/v1/recordings/#{campfire.id}/lines/#{ligne.id}", headers: entetes
    assert_response :forbidden
    assert_equal "à moi", ligne.reload.body
  end

  test "poster sur un recording qui n'est pas un Campfire rend 404" do
    board = @project.tools.find_by(kind: "message_board").root_recording
    post "/api/v1/recordings/#{board.id}/lines", params: { body: "x" }, headers: @auth
    assert_response :not_found
  end

  # ── ISC-408 — notifications ──

  test "notifications : les miennes, du hub courant, marquables lues une à une et en bloc" do
    recording = Recording.compose!(bucket: @project, creator: @user,
                                   parent: @project.tools.find_by(kind: "message_board").root_recording,
                                   recordable: Message.new, title: "Notifiant")
    n1 = Notification.create!(recipient: @user, actor: users(:two), recording: recording, kind: "comment")
    Notification.create!(recipient: @user, actor: users(:two), recording: recording, kind: "boost")

    get "/api/v1/notifications?unread=1", headers: @auth
    assert_response :success
    assert_equal 2, JSON.parse(response.body)["notifications"].size

    post "/api/v1/notifications/#{n1.id}/read", headers: @auth
    assert_response :success
    assert n1.reload.read?

    post "/api/v1/notifications/read_all", headers: @auth
    assert_equal 1, JSON.parse(response.body)["marked_read"]
    get "/api/v1/notifications?unread=1", headers: @auth
    assert_equal 0, JSON.parse(response.body)["notifications"].size
  end

  test "on ne marque jamais la notification d'un autre" do
    recording = Recording.compose!(bucket: @project, creator: @user,
                                   parent: @project.tools.find_by(kind: "message_board").root_recording,
                                   recordable: Message.new, title: "Privée")
    autre = Notification.create!(recipient: users(:two), actor: @user, recording: recording, kind: "comment")
    post "/api/v1/notifications/#{autre.id}/read", headers: @auth
    assert_response :not_found
    assert autre.reload.unread?
  end
end
