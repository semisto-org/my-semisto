require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Connecting a shared mailbox from the hub settings (2026-12-23): Google's
# sign-in, the way back, the confirmation. Every way in is tried by someone who
# should not get through. Fictional people, fake Gmail.
class MailboxConnectionTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  SCREEN = "/app/hub/settings/mailboxes".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def body = JSON.parse(response.body)
  def write(verb, path, **params) = public_send(verb, "/api/v1/hub_settings/mailboxes#{path}", params: params, headers: ORIGIN, as: :json)

  # Leaves for Google; returns what Google was given.
  def leave(**params)
    write(:post, "/authorization", **params)
    assert_response :success
    Rack::Utils.parse_query(URI(body["url"]).query)
  end

  def return_with(sent, **params) = get("/mailboxes/callback", params: { state: sent["state"], code: "code" }.merge(params))
  def refused = Rack::Utils.parse_query(URI(response.location).query)["refused"]

  test "the whole way: Google, the address to confirm, then the history" do
    sent = leave
    assert_equal [ "mail-app", "http://www.example.com/mailboxes/callback", "code", Mailboxes::Config::SCOPE, "offline" ],
                 sent.values_at("client_id", "redirect_uri", "response_type", "scope", "access_type")

    assert_no_enqueued_jobs(only: [ MailboxImportJob, MailboxSyncJob ]) { return_with(sent) }
    mailbox = Mailbox.sole
    assert_redirected_to "#{SCREEN}?confirm=#{mailbox.id}"
    assert mailbox.pending?, "nothing is copied before the address is confirmed"
    assert_equal [ "wallonie@exemple.org", "Wallonie", "plum", @hub, @admin ], [ mailbox.email_address, mailbox.name, mailbox.color, mailbox.hub, mailbox.connected_by ]

    assert_enqueued_with(job: MailboxImportJob) { write(:post, "/#{mailbox.id}/confirm", name: "Hub Wallonie", color: "lime") }
    assert_equal [ "active", "Hub Wallonie", "lime" ], body["mailbox"].values_at("status", "name", "color")
    write(:post, "/#{mailbox.id}/confirm", name: "x", color: "lime")
    assert_response :unprocessable_content
  end

  test "the settings screen says everything but the token" do
    mailbox = create_mailbox
    grant_mail(users(:two))
    get "/api/v1/my/hub/settings/mailboxes"
    assert_response :success
    screen = body["hub_mailboxes"]
    assert screen["available"]
    assert_equal [ mailbox.email_address ], screen["mailboxes"].map { |m| m["email_address"] }
    assert_equal [ users(:two).id ], screen["people"].map { |p| p["id"] }
    assert_includes screen["navigation"].flat_map { |g| g["entrees"] }.map { |e| e["url"] }, SCREEN
    assert_no_match(/token|fake/, response.body.gsub("jetons", "").gsub("api-tokens", ""))
  end

  test "coming back without having left, twice, from another browser or too late leads nowhere" do
    sent = leave
    get "/mailboxes/callback", params: { state: "forged", code: "code" }
    assert_equal "expired", refused

    sent = leave
    travel 20.minutes do
      return_with(sent)
      assert_equal "expired", refused
    end

    sent = leave
    return_with(sent)
    return_with(sent)
    assert_equal "expired", refused, "the way back is used once"

    sent = leave
    cookies.delete("mailbox_connection")
    return_with(sent)
    assert_equal "expired", refused
    assert_equal 1, Mailbox.count
  end

  test "someone who is no longer an admin, or someone else, does not finish the connection" do
    sent = leave
    Membership.find_by(user: @admin, hub: @hub).update_columns(role: "member")
    return_with(sent)
    assert_equal "expired", refused
    assert_equal 0, Mailbox.count
  end

  test "Google's refusals come back as words for the screen" do
    { "access_denied" => "cancelled", "admin_policy_enforced" => "admin_policy_enforced", "server_error" => "google" }.each do |google, ours|
      get "/mailboxes/callback", params: { state: leave["state"], error: google }
      assert_equal ours, refused
    end
    @gmail.scope = "openid"
    return_with(leave)
    assert_equal "scope_missing", refused, "the box « read and send » was left unticked"
    @gmail.scope = Mailboxes::Config::SCOPE
    @gmail.dead = true
    return_with(leave)
    assert_equal "google", refused
    assert_equal 0, Mailbox.count
  end

  test "reconnecting asks for the same address, and catches up at once" do
    mailbox = create_mailbox(status: "access_lost", refresh_token: "1//old", history_id: "7")
    sent = leave(mailbox_id: mailbox.id)
    assert_equal mailbox.email_address, sent["login_hint"]
    @gmail.refresh_token = "1//new"
    assert_enqueued_with(job: MailboxSyncJob) { return_with(sent) }
    assert_redirected_to "#{SCREEN}?connected=#{mailbox.id}"
    assert_equal [ "active", "1//new", "7" ], [ mailbox.reload.status, mailbox.refresh_token, mailbox.history_id ]

    Mailboxes.transport = FakeGmail.new("formations@exemple.org")
    return_with(leave(mailbox_id: mailbox.id))
    assert_equal "other_address", refused
    assert_equal 1, Mailbox.count
  end

  test "a mailbox already followed by another hub stays there" do
    create_mailbox(hub: hubs(:catalunya))
    return_with(leave)
    assert_equal "other_hub", refused
    assert_equal hubs(:catalunya), Mailbox.sole.hub
  end

  test "disconnecting forgets the access and keeps the emails; erasing comes after" do
    mailbox = create_mailbox
    @gmail.deliver(thread: "t1", attachments: [ { filename: "plan.pdf" } ])
    Mailboxes::HistorySync.new(mailbox).call

    write(:delete, "/#{mailbox.id}")
    assert_equal "still_connected", body["error"]["code"]
    write(:post, "/#{mailbox.id}/disconnect")
    assert_equal "disconnected", body["mailbox"]["status"]
    assert_nil mailbox.reload.refresh_token
    assert_equal 1, mailbox.conversations.count

    write(:delete, "/#{mailbox.id}")
    assert_response :no_content
    assert_equal [ 0, 0, 0, 0 ], [ Mailbox, MailConversation, MailMessage, MailAttachment ].map(&:count)
  end

  test "renaming, and refusing a colour that does not exist" do
    mailbox = create_mailbox
    write(:patch, "/#{mailbox.id}", name: "  Hub   Wallonie ", color: "blue")
    assert_equal [ "Hub Wallonie", "blue" ], body["mailbox"].values_at("name", "color")
    write(:patch, "/#{mailbox.id}", color: "javascript")
    assert_response :unprocessable_content
  end

  test "members, tokens and another hub's admins stay out" do
    elsewhere = create_mailbox("ailleurs@exemple.org", hub: hubs(:catalunya))
    write(:patch, "/#{elsewhere.id}", name: "x")
    assert_response :not_found

    token = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    post "/api/v1/hub_settings/mailboxes/authorization", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_equal "screen_only", body["error"]["code"]

    Membership.find_by(user: @admin, hub: @hub).update_columns(role: "member")
    get "/api/v1/my/hub/settings/mailboxes"
    assert_response :forbidden
    write(:post, "/authorization")
    assert_response :forbidden
  end

  test "without Google on the server, the screen says so and nobody leaves" do
    ENV["GOOGLE_MAIL_CLIENT_ID"] = nil
    get "/api/v1/my/hub/settings/mailboxes"
    assert_not body["hub_mailboxes"]["available"]
    write(:post, "/authorization")
    assert_equal "google_not_configured", body["error"]["code"]
  end

  test "a mailbox to reconnect waits on the settings home" do
    create_mailbox(status: "access_lost")
    get "/api/v1/my/hub/settings/overview"
    assert_equal({ "text" => "1 boîte à reconnecter", "attention" => true }, body["hub_settings_overview"]["states"]["mailboxes"])
  end

  test "Nova's own token never opens the Mail lens" do
    assert_not_includes NovaApi::SCOPES, "mail"
  end
end
