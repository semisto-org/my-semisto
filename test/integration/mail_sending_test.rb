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

  test "copie cachée: Gmail is told, the team sees it, and an answer to all never names them" do
    answer(bcc: [ { name: "Odile", email: "Odile@exemple.org" } ])
    leave
    email = @gmail.sent.sole
    assert_equal [ [ "helene@ecole.exemple.org" ], [ "odile@exemple.org" ] ], [ email.to, email.bcc ]
    refute_includes email.text_part.decoded + email.html_part.decoded, "odile@"
    after = opened
    assert_equal [ [ "odile@exemple.org" ], [] ], [ after["messages"].last, after["messages"].first ].map { |m| m["bcc"].pluck("email") }
    refute_includes after["reply"].to_json, "odile@"
  end

  test "bold, italic and lists arrive as such, and leave no star in the plain text" do
    write :post, "/deliveries", mailbox_id: @mailbox.id, to: [ { name: "Odile", email: "odile@exemple.org" } ], subject: "Visite", body: "Prends **ceci** :\n- des *bottes*\n- 2 \\* 1 bêche", files: []
    assert_response :created
    leave
    email = @gmail.sent.sole
    assert_equal "Prends ceci :\n- des bottes\n- 2 * 1 bêche", email.text_part.decoded.force_encoding("UTF-8").delete("\r")
    html = email.html_part.decoded.force_encoding("UTF-8")
    assert_includes html, "<div>Prends <b>ceci</b> :</div>"
    assert_match %r{<ul style="[^"]+"><li>des <i>bottes</i></li><li>2 \* 1 bêche</li></ul>}, html
  end

  test "hidden recipients alone are enough, nobody is not" do
    write :post, "/deliveries", mailbox_id: @mailbox.id, to: [], bcc: [ { name: "Odile", email: "odile@exemple.org" } ], subject: "Portes ouvertes", body: "Bienvenue", files: []
    assert_response :created
    leave
    assert_equal [ nil, [ "odile@exemple.org" ] ], [ @gmail.sent.sole.to, @gmail.sent.sole.bcc ]
    assert_equal "odile@exemple.org", MailConversation.order(:id).last.correspondent_email

    write :post, "/deliveries", mailbox_id: @mailbox.id, to: [], subject: "Portes ouvertes", body: "Bienvenue", files: []
    assert_equal "no_recipient", json.dig("error", "code")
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

  test "a picture shows where one put it, the other files are attached" do
    send_file = lambda do |name, type|
      blob = ApiDirectUpload.store!("bytes of #{name}", user: @me, hub: @hub, filename: name, content_type: type)
      blob.signed_id
    end
    files = [ send_file.("verger.jpg", "image/jpeg"), send_file.("serre.png", "image/png"), send_file.("plan.svg", "image/svg+xml") ]
    body = "Voici :\n![verger.jpg](attached 480)\n![plan.svg](attached) ![partie.png](attached)"
    write(:post, "/deliveries", mailbox_id: @mailbox.id, to: [ { email: "nouveau@exemple.org" } ], subject: "Le verger", body: body, files: files)
    assert_equal [ true, true, false ], json["delivery"]["files"].map { |f| f["picture_url"].present? }
    leave

    email = @gmail.sent.sole
    alternative, *attached = email.parts
    assert_equal [ "multipart/mixed", "multipart/alternative", %w[serre.png plan.svg] ], [ email.mime_type, alternative.mime_type, attached.map(&:filename) ]
    page, picture = alternative.parts.last.parts
    assert_equal [ "multipart/related", "verger.jpg", "bytes of verger.jpg" ], [ alternative.parts.last.mime_type, picture.filename, picture.decoded ]
    assert_match(/\Ainline/, picture["Content-Disposition"].value)
    images = Nokogiri::HTML5.fragment(page.decoded).css("img")
    assert_equal [ [ "cid:#{picture.cid}", "480", "verger.jpg" ] ], images.map { |i| [ i["src"], i["width"], i["alt"] ] }
    assert_includes email.text_part.decoded.force_encoding("UTF-8"), "Voici :\n[image : verger.jpg]"
  end

  test "what cannot leave is refused at once" do
    { { to: [] } => "no_recipient", { to: [ { email: "pas une adresse" } ] } => "invalid_address", { body: " \n" } => "empty_body",
      { to: Array.new(501) { |i| { email: "p#{i}@exemple.org" } } } => "too_many_recipients", { files: [ "faux" ] } => "invalid_signed_id",
      { then: "waiting", waiting_until: Date.current.iso8601 } => "invalid_date",
      { send_at: 1.hour.ago.iso8601 } => "invalid_hour", { send_at: 2.years.from_now.iso8601 } => "invalid_hour", { send_at: "demain" } => "invalid_hour" }.each do |params, error|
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

  test "an email leaves at the hour chosen, and the conversation waits until then" do
    travel_to Time.zone.local(2026, 12, 28, 17, 0) do
      delivery = answer(send_at: "2026-12-29T08:00")
      assert_response :created
      assert_equal [ "scheduled", "2026-12-29T08:00:00.000+01:00" ], delivery.values_at("status", "send_at")
      after = opened["conversation"]
      assert_equal [ "waiting", @me.id, "2026-12-29T08:00:00+01:00" ], [ after["status"], after["assignee"]["id"], after["scheduled_at"] ]
      enter(@colleague)
      get "/api/v1/mail"
      assert_equal [ delivery["id"] ], json.dig("mail", "scheduled").pluck("id")
      write(:post, "/conversations/#{@conversation.id}/transfer", mailbox_id: create_mailbox("academy@exemple.org").id)
      assert_equal "email_scheduled", json.dig("error", "code")
      answer(send_at: "2026-12-29T09:00")
      assert_equal "already_scheduled", json.dig("error", "code")
      perform_enqueued_jobs { MailDeliveryJob.recover }
      assert_empty @gmail.sent
    end
    travel_to Time.zone.local(2026, 12, 29, 8, 0, 20) do
      perform_enqueued_jobs(only: MailDeliveryJob) { 2.times { MailDeliveryJob.recover } }
      assert_equal 1, @gmail.sent.size
      assert_equal [ "done", nil ], opened["conversation"].values_at("status", "scheduled_at")
    end
  end

  test "someone writes before the hour: the email stays, and its author is told" do
    answer(send_at: 1.day.from_now.strftime("%Y-%m-%dT%H:%M"))
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", text: "Finalement non", at: 1.minute.from_now)
    sync
    assert_equal [ "held", "to_handle" ], [ MailDelivery.last.status, @conversation.reload.status ]
    assert Notification.exists?(recipient: @me, mail_conversation: @conversation, kind: "mail_unsent")
    travel(2.days) { perform_enqueued_jobs(only: MailDeliveryJob) { MailDeliveryJob.recover } }
    assert_empty @gmail.sent
  end

  test "an email that waits for its hour can be taken back, or leave now" do
    later = 1.day.from_now.strftime("%Y-%m-%dT%H:%M")
    id = answer(send_at: later)["id"]
    enter(@colleague)
    write(:delete, "/deliveries/#{id}")
    assert_equal "not_yours", json.dig("error", "code")
    enter(@me)
    write(:delete, "/deliveries/#{id}")
    assert_equal [ "cancelled", "to_handle" ], [ json.dig("delivery", "status"), @conversation.reload.status ]
    id = answer(send_at: later)["id"]
    write(:post, "/deliveries/#{id}/retry")
    assert_equal "queued", json.dig("delivery", "status")
    leave
    assert_equal [ 1, "done" ], [ @gmail.sent.size, @conversation.reload.status ]
  end

  test "an email that could not leave at its hour brings the conversation back" do
    answer(send_at: 1.day.from_now.strftime("%Y-%m-%dT%H:%M"))
    @mailbox.update!(status: "access_lost")
    travel(1.day + 1.minute) { perform_enqueued_jobs(only: MailDeliveryJob) { MailDeliveryJob.recover } }
    assert_equal [ "failed", "to_handle" ], [ MailDelivery.last.status, @conversation.reload.status ]
    assert Notification.exists?(recipient: @me, kind: "mail_unsent")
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
