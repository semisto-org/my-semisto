require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « Faire suivre » (Michael, 2026-12-24): an email leaves again to someone else,
# whole, with its pictures and its files. Fictional people, fake Gmail.
class MailForwardsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    Membership.find_or_create_by!(user: @me, hub: @hub) { |m| m.role = "member" }
    grant_mail(@me) unless InterfaceGrant.exists?(user: @me, hub: @hub, interface: "mail")
    @mailbox = create_mailbox
    sign_in_as @me
    post switch_hub_path(@hub)
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", subject: "La cour", text: "Voici le plan.",
                   html: '<style>p{color:red}</style><p onclick="x()">Voici le <b>plan</b>.<img src="cid:logo@ecole"><img src="cid:gone@ecole"></p><script>x()</script>' \
                         '<div class="gmail_quote"><blockquote>Bien avant</blockquote></div>',
                   attachments: [ { filename: "plan.pdf" }, { filename: "logo.png", type: "image/png", content_id: "logo@ecole" } ], at: 1.hour.ago)
    sync
    @conversation = @mailbox.conversations.first!
    @original = @conversation.messages.first!
  end

  def json = JSON.parse(response.body)
  def write(path, **params) = post("/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def sync = Mailboxes::HistorySync.new(@mailbox.reload).call
  def opened(id = @conversation.id) = get("/api/v1/mail/conversations/#{id}").then { json }
  def leave = perform_enqueued_jobs(only: MailDeliveryJob)
  def utf8(part) = part.decoded.force_encoding("UTF-8")

  def forward(**params)
    write("/deliveries", **{ forward_message_id: @original.id, subject: "Fwd: La cour", to: [ { name: "Odile Garnier", email: "odile@exemple.org" } ], body: "Pour **toi**.", files: [] }.merge(params))
    json["delivery"]
  end

  test "the email leaves whole, with its files, in a conversation of its own" do
    write "/messages/#{@original.id}/files"
    assert_response :created
    files = json["files"]
    assert_equal [ "plan.pdf" ], files.pluck("filename"), "the pictures of the text are not files"

    delivery = forward(files: files.pluck("signed_id"))
    assert_response :created
    assert_nil delivery["conversation_id"]
    assert_equal({ "message_id" => @original.id, "conversation_id" => @conversation.id }, delivery["forward"])
    leave

    email = @gmail.sent.sole
    assert_equal [ "Fwd: La cour", [ "odile@exemple.org" ], nil, nil ], [ email.subject, email.to, email.in_reply_to, email.references ]
    text = utf8(email.text_part)
    assert_match(/\APour toi\.\s+---------- Message transféré ----------\r?\nDe : Hélène Marchal <helene@ecole\.exemple\.org>/, text)
    assert_match(/Objet : La cour\r?\nÀ : .+Voici le plan\./m, text)
    html = utf8(email.html_part)
    assert_includes html, "Pour <b>toi</b>."
    assert_includes html, "Voici le <b>plan</b>."
    assert_includes html, "Bien avant"
    assert_includes html, 'src="cid:logo@ecole"'
    %w[onclick <script gone@ecole ms-quote].each { |gone| refute_includes html, gone }
    picture = email.all_parts.find { |p| p.content_id == "<logo@ecole>" }
    assert_match(/inline/, picture.content_disposition)
    assert_equal [ "plan.pdf" ], email.attachments.reject(&:inline?).map(&:filename)
    assert_equal "multipart/mixed", email.mime_type

    trace = opened["forwards"].sole
    assert_equal [ @original.id, @me.id, "odile@exemple.org" ], [ trace["message_id"], trace["author"]["id"], trace["to"].sole["email"] ]
    refute_equal @conversation.id, trace["conversation_id"]
    assert_equal "to_handle", @conversation.reload.status, "nothing was answered"
    assert_empty opened(trace["conversation_id"])["forwards"]
  end

  test "nothing to add: the original speaks for itself, and is not lost on the way" do
    forward(body: "")
    assert_response :created
    delivery = MailDelivery.last
    @original.destroy!
    leave
    assert_empty @gmail.sent
    assert_equal [ "failed", "original_gone" ], [ delivery.reload.status, delivery.problem ]
  end

  test "neither the email nor its files for who does not read the mailbox, nor for a token" do
    write "/messages/#{@original.id}/files"
    assert_response :created
    InterfaceGrant.where(user: @me, hub: @hub, interface: "mail").destroy_all
    write "/messages/#{@original.id}/files"
    assert_response :forbidden
    forward
    assert_response :forbidden
    assert_equal 0, MailDelivery.count
  end

  test "waits for the end of a transfer" do
    @conversation.update_columns(gmail_thread_id: nil)
    forward
    assert_response :conflict
    assert_equal "being_moved", json.dig("error", "code")
  end

  test "a file Gmail no longer has is said" do
    @gmail.purge("m1")
    write "/messages/#{@original.id}/files"
    assert_response :not_found
    assert_equal "attachment_gone", json.dig("error", "code")
  end
end
