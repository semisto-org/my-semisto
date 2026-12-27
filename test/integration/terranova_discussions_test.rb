require "test_helper"
require_relative "../test_helpers/terranova_test_helper"

# The discussions of the hub's maps in Semisto Terranova, read in the
# Messagerie. Fictional people, fake Terranova.
class TerranovaDiscussionsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  KEY = "thl_exemple".freeze
  LINK = "/api/v1/hub_settings/terranova_link".freeze
  MAPS = "/api/v1/my/messaging/maps".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    Terranova.transport = @terranova = FakeTerranova.new
    @terranova.answer "/api/hub/team", { team: { id: 3, name: "Semisto Wallonie", maps: 2 } }
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { Terranova.transport = nil }

  def body = JSON.parse(response.body)
  def link! = TerranovaLink.connect!(hub: @hub, key: KEY, by: @user)

  test "an admin links the hub with a key that works, never shown again" do
    post LINK, params: { key: " #{KEY} " }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ "Semisto Wallonie", "active" ], body.dig("hub_terranova", "link").values_at("team", "state")
    link = @hub.reload.terranova_link
    assert_equal KEY, link.key
    assert_not_includes link.key_ciphertext, KEY

    get "/api/v1/my/hub/settings/terranova"
    assert_equal "Semisto Wallonie", body.dig("hub_terranova", "link", "team")
    assert_not_includes response.body, KEY

    delete LINK, headers: ORIGIN
    assert_response :no_content
    assert_nil @hub.reload.terranova_link
  end

  test "a wrong key never replaces the one that works" do
    link!
    @terranova.answer "/api/hub/team", { code: "invalid_key" }, status: 401
    post LINK, params: { key: "thl_autre" }, headers: ORIGIN, as: :json
    assert_equal [ 422, "invalid_key" ], [ response.status, body.dig("error", "code") ]
    assert_equal KEY, @hub.terranova_link.reload.key
    get "/api/v1/my/hub/settings/terranova"
    assert_equal "refused", body.dig("hub_terranova", "link", "state")
  end

  test "a member who is not an admin links nothing" do
    Membership.find_by(user: @user, hub: @hub).update_columns(role: "member")
    post LINK, params: { key: KEY }, headers: ORIGIN, as: :json
    assert_response :forbidden
    assert_empty @terranova.requests
  end

  test "lists the maps, in the member's name" do
    link!
    @terranova.answer "/api/hub/rooms", { member: { id: 8, name: "Léa" }, rooms: [ { id: 14, name: "Verger du Moulin", address: "Exempleville", open: true, boundary: nil, unread: 2, mentions: 1,
                                                                                    last: { author: "Yanis", mine: false, body: "Plus bas", at: "2026-12-27T10:00:00Z" }, url: "https://terranova.exemple.org/messages/maps/14" } ] }
    get MAPS
    rooms = body["map_rooms"]
    assert_equal "ready", rooms["state"]
    assert_equal [ 14, 2, 1, "Plus bas" ], rooms["rooms"].sole.then { [ _1["id"], _1["unread"], _1["mentions"], _1.dig("last", "excerpt") ] }
    assert_equal({ verb: "GET", path: "/api/hub/rooms", key: "Bearer #{KEY}", emails: @user.email_address }, @terranova.requests.last)
  end

  test "says why there is nothing, and never fails the Messagerie" do
    get MAPS
    assert_equal "off", body.dig("map_rooms", "state")

    link!
    @terranova.answer "/api/hub/rooms", { code: "unknown_member" }, status: 403
    get MAPS
    assert_equal "unknown_member", body.dig("map_rooms", "state")

    @terranova.down = true
    get MAPS
    assert_response :success
    assert_equal "unreachable", body.dig("map_rooms", "state")
  end

  test "reads a discussion and a file of it" do
    link!
    message = { id: 5, parentId: nil, body: "@Léa on garde #Mare ?", author: { id: 9, name: "Yanis", avatarUrl: "/x" }, createdAt: "2026-12-27T10:00:00Z", editedAt: nil,
                mentions: [ { id: 8, handle: "Léa" } ], applause: { count: 1, mine: true, names: [ "Léa" ] }, features: [ { id: 77, name: "Mare", layer: "water", kind: "pond" } ],
                location: [ 4.8, 50.3 ], photo: nil, document: { id: 4, title: "Plan", kind: "plan", byteSize: 2048 }, voice: { seconds: 4, peaks: [ 10, 80 ] }, fieldCheck: { taskId: 1, done: false } }
    @terranova.answer "/api/hub/maps/14/messages?before=60", { member: { id: 8, name: "Léa" }, map: { id: 14, name: "Verger du Moulin", open: true, url: "https://terranova.exemple.org/messages/maps/14" },
                                                               lastReadAt: nil, older: false, messages: [ message, { id: 6, parentId: 5, deleted: true, body: "Message supprimé", author: { id: 8, name: "Léa" }, createdAt: "2026-12-27T10:01:00Z" } ] }
    get "#{MAPS}/14/messages", params: { before: 60 }
    assert_response :success
    first, answer = body["messages"]
    assert_equal [ false, [ "Léa" ], { "seconds" => 4, "peaks" => [ 10, 80 ] }, { "done" => false } ], first.values_at("mine", "mentions", "voice", "to_check_on_site")
    assert_match %r{/maps/14\?feature=77\z}, first["elements"].sole["url"]
    assert_equal [ 5, true, true ], answer.values_at("parent_id", "deleted", "mine")

    @terranova.answer "/api/hub/maps/14/messages/5/voice", { url: "https://terranova.exemple.org/f/1", expiresIn: 3600 }
    get "#{MAPS}/14/messages/5/voice"
    assert_equal "https://terranova.exemple.org/f/1", body["url"]
    @terranova.answer "/api/hub/maps/14/read", {}, status: 204
    post "#{MAPS}/14/read", headers: ORIGIN
    assert_response :no_content
    assert_equal "POST", @terranova.requests.last[:verb]
    get "#{MAPS}/15/messages"
    assert_response :not_found
  end

  test "writes in the member's name, and passes a file on" do
    link!
    message = { id: 9, parentId: 5, body: "**Oui**", author: { id: 8, name: "Léa" }, createdAt: "2026-12-27T11:00:00Z", canEdit: true, canDelete: true }
    @terranova.answer "/api/hub/maps/14/messages", { member: { id: 8 }, message: message }, status: 201
    post "#{MAPS}/14/messages", params: { body: "**Oui**", parent_id: 5, key: "abcd-1234" }, headers: ORIGIN, as: :json
    assert_response :created
    assert_equal [ 9, 5, true, true ], body["message"].values_at("id", "parent_id", "mine", "can_edit")
    assert_equal({ body: "**Oui**", parent_id: 5, key: "abcd-1234" }, @terranova.requests.last[:form])
    assert_equal @user.email_address, @terranova.requests.last[:emails]

    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.pdf", content_type: "application/pdf",
                                                  metadata: { ApiDirectUpload::MARKER => { "user_id" => @user.id, "hub_id" => @hub.id } })
    post "#{MAPS}/14/messages", params: { body: "", file: blob.signed_id }, headers: ORIGIN, as: :json
    assert_equal blob, @terranova.requests.last[:form][:file]
    asked = @terranova.requests.size
    post "#{MAPS}/14/messages", params: { body: "", file: "faux" }, headers: ORIGIN, as: :json
    assert_equal [ 422, "invalid_signed_id", asked ], [ response.status, body.dig("error", "code"), @terranova.requests.size ]

    @terranova.answer "/api/hub/maps/14/messages", { code: "invalid", message: "Trop long" }, status: 422
    post "#{MAPS}/14/messages", params: { body: "x" }, headers: ORIGIN, as: :json
    assert_equal [ 422, { "code" => "invalid", "message" => "Trop long" } ], [ response.status, body["error"] ]
  end

  test "edits, applauds and deletes" do
    link!
    message = { id: 9, parentId: nil, body: "Non", author: { id: 8, name: "Léa" }, createdAt: "2026-12-27T11:00:00Z", applause: { count: 1, mine: true, names: [ "Léa" ] } }
    @terranova.answer "/api/hub/maps/14/messages/9", { member: { id: 8 }, message: message }
    @terranova.answer "/api/hub/maps/14/messages/9/applause", { member: { id: 8 }, message: message }
    patch "#{MAPS}/14/messages/9", params: { body: "Non" }, headers: ORIGIN, as: :json
    assert_equal [ "PATCH", { body: "Non" } ], @terranova.requests.last.values_at(:verb, :form)
    post "#{MAPS}/14/messages/9/applause", headers: ORIGIN
    assert body["message"]["applause"]["mine"]
    delete "#{MAPS}/14/messages/9/applause", headers: ORIGIN
    assert_equal "DELETE", @terranova.requests.last[:verb]
    delete "#{MAPS}/14/messages/9", headers: ORIGIN
    assert_response :no_content

    @terranova.answer "/api/hub/maps/14/messages/9", { code: "not_yours" }, status: 403
    delete "#{MAPS}/14/messages/9", headers: ORIGIN
    assert_equal [ 403, "not_yours" ], [ response.status, body.dig("error", "code") ]
  end

  test "an address nobody proved does not open a colleague's discussions" do
    link!
    @user.update!(email_address: "collegue@exemple.org")
    asked = @terranova.requests.size
    get MAPS
    assert_equal [ "unknown_member", true ], body["map_rooms"].values_at("state", "email_unproven")
    assert_equal asked, @terranova.requests.size

    # The code sent there came back: the address is theirs.
    LoginCode.redeem_token(LoginCode.issue_for(@user, sent_to: "collegue@exemple.org").token)
    assert_equal [ "collegue@exemple.org" ], @user.reload.proven_emails
  end

  test "an unproven address stays so once it is secondary" do
    member = @user.member || members(:one_member).tap { |m| @user.update!(member: m) }
    @user.update!(email_address: "collegue@exemple.org")
    mine = member.reload.secondary_emails.create!(email: "moi@exemple.org", confirmed_at: Time.current)
    mine.make_primary!
    assert_equal [ "moi@exemple.org" ], @user.reload.proven_emails
    assert_not member.secondary_emails.find_by(email: "collegue@exemple.org").confirmed?
  end

  test "the level chosen goes to Terranova" do
    link!
    @terranova.answer "/api/hub/maps/12/level", {}
    put "#{MAPS}/12/level", params: { level: "mentions" }, headers: ORIGIN, as: :json
    assert_response :no_content
    assert_equal [ "PUT", { level: "mentions" } ], @terranova.requests.last.values_at(:verb, :form)
  end

  test "the client's side is told apart, read and written on its own paths" do
    link!
    said = { author: "Nora", mine: false, body: "Chaque hiver", at: "2026-12-27T10:00:00Z" }
    @terranova.answer "/api/hub/rooms", { member: { id: 8 }, rooms: [
      { id: 14, name: "Verger du Moulin", open: true, unread: 0, mentions: 0, last: nil, client: { people: [ "Nora" ], open: true, unread: 1, mentions: 0, last: said, url: "https://terranova.exemple.org/messages/maps/14/client" } },
      { id: 15, name: "Jardin", open: true, unread: 0, mentions: 0, last: nil, client: nil }
    ] }
    get MAPS
    with, without = body["map_rooms"]["rooms"]
    assert_equal [ 0, [ "Nora" ], 1, "Chaque hiver" ], [ with["unread"], *with["client"].values_at("people", "unread"), with["client"]["last"]["excerpt"] ]
    assert_nil without["client"]

    message = { id: 5, body: "Chaque hiver", author: { id: -3, name: "Nora" }, client: true, byEmail: true, createdAt: "2026-12-27T10:00:00Z" }
    @terranova.answer "/api/hub/maps/14/client/messages", { member: { id: 8 }, map: { id: 14, name: "Verger du Moulin", open: true }, older: false,
                                                            guests: [ { id: 3, name: "Nora", emails: true, lastReadAt: nil } ], messages: [ message ], message: message }
    get "#{MAPS}/14/client/messages"
    assert_equal({ "id" => 3, "name" => "Nora", "emails" => true, "last_read_at" => nil }, body["guests"].sole)
    assert_equal [ true, true, false ], body["messages"].sole.values_at("client", "by_email", "mine")
    post "#{MAPS}/14/client/messages", params: { body: "Merci" }, headers: ORIGIN, as: :json
    assert_equal "/api/hub/maps/14/client/messages", @terranova.requests.last[:path]

    # Meant for the team: no parameter sends it to the client.
    post "#{MAPS}/14/messages?side=client", params: { body: "Entre nous", side: "client" }, headers: ORIGIN, as: :json
    assert_equal "/api/hub/maps/14/messages", @terranova.requests.last[:path]

    @terranova.answer "/api/hub/maps/14/client/messages", { code: "no_guest" }, status: 422
    post "#{MAPS}/14/client/messages", params: { body: "Il y a quelqu'un ?" }, headers: ORIGIN, as: :json
    assert_equal [ 422, "no_guest" ], [ response.status, body.dig("error", "code") ]
  end
end
