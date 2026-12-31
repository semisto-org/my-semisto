require "test_helper"

# ISC-407 (solde) — le fil d'activité honore l'accès projet, le journal d'un
# recording raconte ses gestes, « la totale » compte juste.
class ApiActivityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Fil", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "A", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Né ce soir")
    # Le journal naît des GESTES (record_event!), pas de la composition : on en pose un.
    @message.comment!(creator: @user, body: "<div>premier geste</div>")
  end

  test "activity : le fil rend les événements visibles, filtrables par projet" do
    get "/api/v1/activity?project_id=#{@project.id}", headers: @auth
    assert_response :success
    events = JSON.parse(response.body)["events"]
    assert events.any?, "le commentaire doit avoir laissé un événement au fil"
    assert(events.all? { |e| e["project_id"] == @project.id })
  end

  test "activity : un projet invite_only d'autrui reste muet pour un non-admin" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    Membership.find_by(user: other, hub: @hub).update_column(:role, "member")
    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: @user, access: "invite_only")
    private.project_memberships.create!(user: @user)
    board = private.install_tool!(kind: "message_board", name: "B", creator: @user).root_recording
    secret = Recording.compose!(bucket: private, creator: @user, parent: board, recordable: Message.new, title: "Secret")
    secret.comment!(creator: @user, body: "<div>Secret</div>")

    token = ApiToken.create!(user: other, hub: @hub, name: "nu")
    get "/api/v1/activity", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_no_match(/Secret/, response.body)
  end

  test "recordings/{id}/events : le journal d'un recording" do
    get "/api/v1/recordings/#{@message.id}/events", headers: @auth
    assert_response :success
    assert JSON.parse(response.body)["events"].any?
  end

  test "everything : les comptes par type + les récents" do
    get "/api/v1/everything", headers: @auth
    assert_response :success
    out = JSON.parse(response.body)
    assert_operator out["counts"]["Message"].to_i, :>=, 1
    assert(out["recents"].any? { |r| r["title"] == "Né ce soir" })
  end
end
