require "test_helper"

# Les gestes ••• communs à tout élément (GET /recordings/:id/gestures) : le
# serveur dit ce que la personne peut faire, avec les mêmes prédicats que le ••• de la v1.
class ApiGestesDeLElementTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)   # admin de wallonie
    @autre = users(:two)  # membre de wallonie
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @cible = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "circle", creator: @user)
    @cible.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new, title: "Point météo")
    @auth = auth_for(@user)
  end

  def auth_for(user, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "un message d'un projet où l'on écrit offre tous les gestes" do
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["writable"]
    assert json["movable"]
    assert json["copyable"]
    assert json["spotlightable"]
    assert_not json["spotlighted"]
    assert json["shareable"]
    assert_nil json["public_link"]
    assert_includes json["destinations"].map { |d| d["id"] }, @cible.id
    assert_not_includes json["destinations"].map { |d| d["id"] }, @project.id
  end

  test "le lien public et la mise en avant se lisent après coup" do
    post "/api/v1/recordings/#{@message.id}/public_link", params: { include_comments: true }, headers: @auth, as: :json
    post "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert json["spotlighted"]
    assert_equal @message.reload.public_link.token, json.dig("public_link", "token")
    assert json.dig("public_link", "active")
    assert_includes json["events"].map { |e| e["action"] }, "spotlighted"
  end

  test "un projet sur invitation se lit sans qu'aucun geste soit offert à qui n'en est pas membre" do
    @project.update!(access: "invite_only")
    @project.project_memberships.where(user: @autre).destroy_all
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@autre), as: :json
    assert_response :success
    assert_not json["writable"]
    assert_not json["movable"]
    assert_not json["copyable"]
    assert_not json["spotlightable"]
    assert_not json["shareable"]
    assert_empty json["destinations"]
    assert_nil json["public_link"]
  end

  test "un élément d'un autre hub reste introuvable" do
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@user, hub: hubs(:catalunya)), as: :json
    assert_response :not_found
  end
end
