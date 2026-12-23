require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Writing from the Mail space (2026-12-23): ten seconds to take it back, never
# twice, never over someone else's answer. Fictional people, fake Gmail.
class MailSendingTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    [ @me, @colleague ].each { |u| grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail") }
    @mailbox = create_mailbox
    enter(@me)
    @gmail.sender_name = "Semisto Wallonie"
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", to: "wallonie@exemple.org, Marc <marc@ecole.exemple.org>",
                   subject: "La cour de l'école", text: "Bonjour,\n\nOn commence quand ?\n\nLe lun. 21 déc. 2026 à 9:00, Wallonie a écrit :\n> Bonjour", at: 1.hour.ago)
    sync
    @conversation = @mailbox.conversations.first!
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def write(verb, path, **params) = public_send(verb, "/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def sync = Mailboxes::HistorySync.new(@mailbox.reload).call
  def opened = get("/api/v1/mail/conversations/#{@conversation.id}").then { json }

  def answer(**params)
    write(:post, "/deliveries", **{ conversation_id: @conversation.id, seen_message_id: @conversation.latest_message.id, to: [ { name: "Hélène Marchal", email: "helene@ecole.exemple.org" } ],
                                    body: "Bonjour Hélène,\n\nVoir https://exemple.org/plan.\n\nCamille" }.merge(params))
    json["delivery"]
  end

  def leave = perform_enqueued_jobs(only: MailDeliveryJob)

  test "an answer reaches everyone, in the right thread, and the conversation is done" do
    assert_equal({ "to" => [ { "name" => "Hélène Marchal", "email" => "helene@ecole.exemple.org" } ], "cc" => [ { "name" => "Marc", "email" => "marc@ecole.exemple.org" } ] },
                 opened["reply"])
    delivery = answer(cc: [ { name: "Marc", email: "marc@ecole.exemple.org" } ])
    assert_response :created
    assert_equal [ "queued", true ], delivery.values_at("status", "mine")
    assert_equal [ delivery["id"] ], opened["deliveries"].map { |d| d["id"] }
    assert_empty @gmail.sent, "nothing leaves before the ten seconds"
    assert_enqueued_with(job: MailDeliveryJob, at: MailDelivery.last.send_at)

    leave
    email = @gmail.sent.sole
    assert_equal [ [ "wallonie@exemple.org" ], [ "helene@ecole.exemple.org" ], [ "marc@ecole.exemple.org" ] ], [ email.from, email.to, email.cc ]
    assert_equal "Semisto Wallonie", email[:from].display_names.first
    assert_equal [ "Re: La cour de l'école", "m1@exemple.org", "m1@exemple.org" ], [ email.subject, email.in_reply_to, email.references ]
    text = email.text_part.decoded.force_encoding("UTF-8")
    assert_includes text, "Bonjour Hélène,"
    assert_match(/Hélène Marchal a écrit :\s+> Bonjour,\s+>\s+> On commence quand \?\s*\z/, text)
    html = email.html_part.decoded.force_encoding("UTF-8")
    assert_includes html, '<a href="https://exemple.org/plan">https://exemple.org/plan</a>.'
    refute_includes html, "a écrit :\n> Bonjour"

    after = opened
    assert_empty after["deliveries"]
    assert_equal [ "done", @me.id, false ], [ after["conversation"]["status"], after["conversation"]["assignee"]["id"], after["conversation"]["unread"] ]
    assert_equal [ true, @me.id ], [ after["messages"].last["outgoing"], after["messages"].last["author"]["id"] ]
    assert_equal "Bonjour Hélène,\n\nVoir https://exemple.org/plan.\n\nCamille", after["messages"].last["body"]["text"]
    assert_equal "t", @gmail.message(MailDelivery.last.gmail_id)["threadId"]
  end

  test "« Envoyer et attendre », and an assigned conversation keeps its person" do
    @conversation.update!(assignee: @colleague)
    answer(then: "waiting", waiting_until: 3.days.from_now.to_date.iso8601)
    leave
    assert_equal [ "waiting", 3.days.from_now.to_date, @colleague ], [ @conversation.reload.status, @conversation.waiting_until, @conversation.assignee ]
  end

  test "taken back in time, it never leaves and comes back whole" do
    id = answer["id"]
    enter(@colleague)
    write(:delete, "/deliveries/#{id}")
    assert_response :forbidden
    enter(@me)
    write(:delete, "/deliveries/#{id}")
    assert_response :success
    assert_match(/\ABonjour Hélène/, json["delivery"]["body"])
    leave
    assert_empty @gmail.sent
    assert_empty opened["deliveries"]

    sent = answer["id"]
    leave
    write(:delete, "/deliveries/#{sent}")
    assert_equal [ 409, "too_late" ], [ response.status, json.dig("error", "code") ]
  end

  test "one answer at a time, and only to what one has read" do
    seen = @conversation.latest_message.id
    @gmail.deliver(thread: "t", text: "Encore une chose")
    sync
    answer(seen_message_id: seen)
    assert_equal [ 409, "newer_message" ], [ response.status, json.dig("error", "code") ]
    answer
    assert_response :created
    enter(@colleague)
    answer
    assert_equal [ 409, "being_answered" ], [ response.status, json.dig("error", "code") ]
  end

  test "someone answered from Gmail meanwhile: it is held, then sent if one insists" do
    id = answer["id"]
    @gmail.deliver(thread: "t", from: "wallonie@exemple.org", to: "helene@ecole.exemple.org", labels: %w[SENT], text: "Réponse depuis Gmail")
    leave
    assert_empty @gmail.sent
    assert_equal [ "held" ], opened["deliveries"].map { |d| d["status"] }
    get "/api/v1/mail"
    assert_equal [ id ], json["mail"]["stopped"].map { |d| d["id"] }

    enter(@colleague)
    write(:post, "/deliveries/#{id}/retry")
    assert_response :success
    leave
    assert_equal 1, @gmail.sent.size
    assert_equal @me.id, opened["messages"].last["author"]["id"]
  end

  test "Google refuses, breaks down or drops the access: never sent twice, always said" do
    { [ 400, "invalidArgument" ] => "refused", [ 500, "backendError" ] => "unsure", [ nil, "unreachable" ] => "unsure" }.each do |(status, code), problem|
      @gmail.sending_error = Mailboxes::ApiError.new("no", code: code, http_status: status)
      id = answer["id"]
      leave
      assert_equal [ "failed", problem ], opened["deliveries"].sole.values_at("status", "problem")
      write(:delete, "/deliveries/#{id}")
    end
    @gmail.sending_error = nil
    @gmail.dead = true
    Rails.cache.clear
    answer
    leave
    assert_equal "access_lost", opened["deliveries"].sole["problem"]
    assert @mailbox.reload.access_lost?
    answer
    assert_equal "mailbox_inactive", json.dig("error", "code")
    assert_empty @gmail.sent
  end

  test "a server that stopped half-way neither loses nor doubles an email" do
    lost, doubtful = Array.new(2) { MailDelivery.create!(mailbox: @mailbox, author: @me, to_people: [ { email: "a@exemple.org" } ], body_text: "x", send_at: 5.minutes.ago) }
    doubtful.update_columns(status: "sending", updated_at: 1.hour.ago)
    perform_enqueued_jobs(only: MailDeliveryJob) { MailDeliveryJob.recover }
    assert lost.reload.sent?
    assert_equal [ "failed", "unsure" ], [ doubtful.reload.status, doubtful.problem ]
    assert_no_difference(-> { @gmail.sent.size }) { MailDeliveryJob.perform_now(lost) }
  end

  test "a new email with a file opens its own conversation" do
    blob = ApiDirectUpload.reserve!(user: @me, hub: @hub, filename: "plan été.pdf", byte_size: 4, checksum: Digest::MD5.base64digest("%PDF"), content_type: "application/pdf")
    blob.service.upload(blob.key, StringIO.new("%PDF"))
    write(:post, "/deliveries", mailbox_id: @mailbox.id, to: [ { email: "Nouveau@Exemple.org" } ], subject: "Bienvenue", body: "Bonjour", files: [ blob.signed_id ])
    assert_response :created
    leave
    email = @gmail.sent.sole
    assert_equal [ [ "nouveau@exemple.org" ], "Bienvenue", nil ], [ email.to, email.subject, email.in_reply_to ]
    assert_equal [ [ "plan été.pdf", "%PDF" ] ], email.attachments.map { |a| [ a.filename, a.decoded ] }
    assert_equal "multipart/alternative", email.parts.first.mime_type
    created = MailDelivery.last.mail_conversation
    assert_equal [ "Bienvenue", @me ], [ created.subject, created.assignee ]
    travel 4.days do
      perform_enqueued_jobs { MailCleanupJob.perform_now }
      assert_empty MailDelivery.all
      refute ActiveStorage::Blob.exists?(blob.id)
    end
  end

  test "what cannot leave is refused at once" do
    { { to: [] } => "no_recipient", { to: [ { email: "pas une adresse" } ] } => "invalid_address", { body: " \n" } => "empty_body",
      { to: Array.new(51) { |i| { email: "p#{i}@exemple.org" } } } => "too_many_recipients", { files: [ "faux" ] } => "invalid_signed_id",
      { then: "waiting", waiting_until: Date.current.iso8601 } => "invalid_date" }.each do |params, error|
      answer(**params)
      assert_equal [ 422, error ], [ response.status, json.dig("error", "code") ]
    end
    assert_empty MailDelivery.all
  end

  test "neither a borrowed identity nor another hub writes here" do
    foreign = create_mailbox("autre@exemple.org", hub: hubs(:catalunya))
    write(:post, "/deliveries", mailbox_id: foreign.id, to: [ { email: "a@exemple.org" } ], body: "x", subject: "x")
    assert_response :not_found
    theirs = MailDelivery.create!(mailbox: foreign, author: @me, to_people: [], body_text: "x", send_at: 1.minute.from_now)
    write(:delete, "/deliveries/#{theirs.id}")
    assert_response :not_found
    InterfaceGrant.where(user: @me, interface: "mail").delete_all
    answer
    assert_response :forbidden
  end

  test "who else is here, and writing" do
    write(:put, "/conversations/#{@conversation.id}/presence", writing: true)
    assert_empty json["presences"]
    enter(@colleague)
    write(:put, "/conversations/#{@conversation.id}/presence")
    assert_equal [ [ @me.id, true ] ], json["presences"].map { |p| p.values_at("id", "writing") }
    travel(1.minute) { assert_empty opened["presences"] }
    enter(@me)
    write(:delete, "/conversations/#{@conversation.id}/presence")
    enter(@colleague)
    assert_empty opened["presences"]
  end

  test "the people we already wrote with are suggested, accents or not" do
    { "helen" => 1, "ECOLE" => 1, "h" => 0, "%%" => 0 }.each do |q, count|
      get "/api/v1/mail/recipients", params: { q: q }
      assert_equal count, json["recipients"].size, q
    end
  end
end
