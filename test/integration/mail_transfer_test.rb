require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# A conversation changes mailbox (2026-12-23): the emails themselves move in
# Gmail, with what the team said about them. Fictional people, fake Gmail.
class MailTransferTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @academy_gmail = FakeGmail.new("formations@exemple.org")
    Mailboxes.transport = FakeGoogle.new(@gmail, @academy_gmail)
    @wallonie = create_mailbox(refresh_token: "1//wallonie@exemple.org")
    @academy = create_mailbox("formations@exemple.org", name: "Academy", color: "red", refresh_token: "1//formations@exemple.org")
    post session_path, params: { email_address: @me.email_address, password: "password" }
    post switch_hub_path(@hub)
    @first = @gmail.deliver(thread: "t", subject: "Quelle formation ?", at: 2.hours.ago, attachments: [ { filename: "plan.pdf" } ])
    @answer = @gmail.deliver(thread: "t", from: "Semisto <wallonie@exemple.org>", to: "helene@ecole.exemple.org", labels: %w[SENT], text: "La journée découverte", at: 90.minutes.ago)
    @last = @gmail.deliver(thread: "t", text: "Et pour deux ?", at: 1.hour.ago)
    sync
    @conversation = @wallonie.conversations.sole
  end

  test "the emails themselves change mailbox, at once for the team" do
    @conversation.messages.find_by!(gmail_id: @answer).update!(author: @colleague)
    @conversation.comments.create!(creator: @me, body: "Plutôt pour l'Academy")

    transfer assignee_id: @colleague.id
    assert_response :success
    row = json["conversation"]
    assert_equal [ "Academy", true, @colleague.id ], [ row["mailbox"]["name"], row["moving"], row["assignee"]["id"] ]
    answer_it
    assert_response :conflict
    assert_equal "being_moved", json["error"]["code"]

    perform_enqueued_jobs
    @conversation.reload
    assert_equal [ @academy, "in-f1", false, "to_handle", true ], [ @conversation.mailbox, @conversation.gmail_thread_id, @conversation.moving?, @conversation.status, @conversation.in_inbox ]
    assert_equal 3, @academy_gmail.inserted.size
    assert_equal [ %w[INBOX UNREAD], [], %w[INBOX UNREAD] ], @academy_gmail.inserted.map { |id| @academy_gmail.labels(id) }
    assert_equal [ true ] * 3, [ @first, @answer, @last ].map { |id| @gmail.labels(id).include?("TRASH") }
    assert_equal [ [ false, nil ], [ true, @colleague.id ], [ false, nil ] ], @conversation.messages.visible.order(:sent_at).pluck(:outgoing, :author_id)
    assert_equal [ @academy.id ], @conversation.messages.distinct.pluck(:mailbox_id)

    # Its files are read where they now stand, and the answer leaves from there.
    get "/api/v1/mail/conversations/#{@conversation.id}"
    get json["messages"].first["attachments"].sole["url"]
    assert_response :success
    get "/api/v1/mail/conversations/#{@conversation.id}"
    assert_equal [ [ "helene@ecole.exemple.org" ], [] ], [ json["reply"]["to"].map { |p| p["email"] }, json["reply"]["cc"] ]
    assert_equal [ [ "done", "Wallonie", "Academy" ] ], json["transfers"].map { |t| t.values_at("status", "from", "to") }
    assert_equal 1, json["comments"].size
    answer_it
    perform_enqueued_jobs
    assert_equal [ 0, 1 ], [ @gmail.sent.size, @academy_gmail.sent.size ]
  end

  test "neither mailbox shows it twice" do
    transfer
    perform_enqueued_jobs
    assert_no_difference(-> { MailConversation.count }) { 2.times { sync } }
    assert_equal 3, @conversation.messages.visible.count
  end

  test "an email that still arrives in the first mailbox joins it" do
    transfer assignee_id: @colleague.id
    perform_enqueued_jobs
    @conversation.reload.change_status!("done")
    perform_enqueued_jobs
    Notification.delete_all

    # The same thread, then a new one that Gmail did not tie to it.
    same = @gmail.deliver(thread: "t", text: "J'oubliais")
    sync
    answers = @gmail.deliver(thread: "t2", text: "Encore moi", headers: { "In-Reply-To" => "<#{@last}@exemple.org>" })
    sync
    perform_enqueued_jobs
    sync

    assert_equal [ @conversation ], MailConversation.all.to_a
    assert_equal [ 5, "to_handle" ], [ @conversation.messages.visible.count, @conversation.reload.status ]
    assert(@gmail.labels(same).include?("TRASH") && @gmail.labels(answers).include?("TRASH"))
    assert_equal [ "mail_message" ], Notification.where(recipient: @colleague).pluck(:kind)
  end

  test "a conversation comes back to the mailbox it had left" do
    transfer
    perform_enqueued_jobs
    @academy_gmail.deliver(thread: "in-f1", text: "Merci !")
    sync
    post "/api/v1/mail/conversations/#{@conversation.id}/transfer", params: { mailbox_id: @wallonie.id }, headers: ORIGIN, as: :json
    perform_enqueued_jobs
    2.times { sync }
    assert_equal [ @conversation ], MailConversation.all.to_a
    assert_equal [ @wallonie, 4 ], [ @conversation.reload.mailbox, @conversation.messages.visible.count ]
  end

  test "an email both mailboxes had received is not placed twice" do
    @academy_gmail.deliver(thread: "both", text: "Bonjour", headers: { "Message-ID" => "<#{@first}@exemple.org>" })
    sync
    twin = @academy.conversations.sole
    twin.comments.create!(creator: @colleague, body: "Je regarde")

    transfer
    perform_enqueued_jobs
    2.times { sync }
    assert_equal [ @conversation ], MailConversation.all.to_a
    assert_equal [ "both", 3, 1, 2 ], [ @conversation.reload.gmail_thread_id, @conversation.messages.visible.count, @conversation.comments.count, @academy_gmail.inserted.size ]
  end

  test "a hiccup of Gmail places nothing twice" do
    @academy_gmail.insert_errors = [ nil, error(503) ]
    transfer
    2.times { perform_enqueued_jobs }
    assert_equal [ 3, "done" ], [ @academy_gmail.inserted.size, MailTransfer.sole.status ]
  end

  test "when Gmail refuses, the conversation returns where it was" do
    @academy_gmail.insert_errors = [ error(400) ]
    transfer
    perform_enqueued_jobs
    assert_equal [ @wallonie, "t", "failed" ], [ @conversation.reload.mailbox, @conversation.gmail_thread_id, MailTransfer.sole.status ]
    assert_not @gmail.labels(@last).include?("TRASH")
    transfer
    assert_response :success
  end

  test "taken back in time, nothing has moved; later, the emails travel back" do
    transfer
    late = @gmail.deliver(thread: "t", text: "Autre chose")
    undo
    assert_equal [ [ @conversation.id ], [] ], [ json["done"], json["refused"] ]
    perform_enqueued_jobs
    assert_equal [ @wallonie, "t", 4 ], [ @conversation.reload.mailbox, @conversation.gmail_thread_id, @conversation.messages.visible.count ]
    assert_equal [ [], false ], [ @academy_gmail.inserted, @gmail.labels(late).include?("TRASH") ]
    get "/api/v1/mail/conversations/#{@conversation.id}"
    assert_empty json["transfers"]

    transfer
    MailTransfer.last.begin!
    undo
    assert_equal [ [], [ { "id" => @conversation.id, "code" => "being_moved" } ] ], json.values_at("done", "refused")
    perform_enqueued_jobs
    undo
    perform_enqueued_jobs
    2.times { sync }
    assert_equal [ @wallonie, 4 ], [ @conversation.reload.mailbox, @conversation.messages.visible.count ]
    assert_equal [ @conversation ], MailConversation.all.to_a
  end

  test "an email that arrives while one hesitates is not lost" do
    transfer
    @gmail.deliver(thread: "t", text: "Autre chose")
    sync
    MailTransfer.sole.cancel!
    perform_enqueued_jobs
    assert_equal 4, @conversation.messages.visible.count
  end

  test "what is refused" do
    transfer mailbox_id: @wallonie.id
    assert_equal "same_mailbox", json["error"]["code"]
    @academy.disconnect!
    transfer
    assert_equal "mailbox_inactive", json["error"]["code"]
    @academy.update!(status: "active", refresh_token: "1//formations@exemple.org")

    answer_it
    assert_response :created
    transfer
    assert_equal [ 409, "being_answered" ], [ response.status, json["error"]["code"] ]

    other = create_mailbox("ailleurs@exemple.org", hub: hubs(:catalunya), name: "Ailleurs")
    transfer mailbox_id: other.id
    assert_response :not_found
  end

  private

  def json = response.parsed_body
  def error(status) = Mailboxes::ApiError.new("#{status}", http_status: status)
  def sync = [ @wallonie, @academy ].each { |m| Mailboxes::HistorySync.new(m.reload).call }

  def transfer(**attributes)
    post "/api/v1/mail/conversations/#{@conversation.id}/transfer", params: { mailbox_id: @academy.id }.merge(attributes), headers: ORIGIN, as: :json
  end

  def undo
    post "/api/v1/mail/batch", params: { conversation_ids: [ @conversation.id ], undo_transfer: true }, headers: ORIGIN, as: :json
    assert_response :success
  end

  def answer_it
    post "/api/v1/mail/deliveries", headers: ORIGIN, as: :json,
                                    params: { conversation_id: @conversation.id, seen_message_id: @conversation.reload.latest_message.id, to: [ { email: "helene@ecole.exemple.org" } ], body: "Avec plaisir" }
  end
end
