require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « Faire relire »: a colleague reads an email before it leaves (2026-12-24).
# Camille writes, Lucas reads. Fictional people, fake Gmail.
class MailReviewsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  HELENE = { name: "Hélène Marchal", email: "helene@ecole.exemple.org" }.freeze
  TEXT = "Bonjour Hélène,\n\nOn commence en mars.\n\nCamille".freeze

  setup do
    @hub = hubs(:wallonie)
    @camille = users(:one)
    @lucas = users(:two)
    @zoe = User.create!(email_address: "zoe@exemple.org", password: "password", first_name: "Zoé", last_name: "Dubois")
    [ @camille, @lucas, @zoe ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    [ @camille, @lucas ].each { |u| grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail") }
    @camille.update!(first_name: "Camille", last_name: "Renard")
    @lucas.update!(first_name: "Lucas", last_name: "Petit")
    Notification.delete_all
    @mailbox = create_mailbox
    @gmail.sender_name = "Semisto Wallonie"
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", to: "wallonie@exemple.org", subject: "La cour de l'école", text: "On commence quand ?", at: 1.hour.ago)
    Mailboxes::HistorySync.new(@mailbox.reload).call
    @conversation = @mailbox.conversations.first!
    enter(@camille)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def write(verb, path, **params) = public_send(verb, "/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def code = json.dig("error", "code")
  def space = get("/api/v1/mail").then { json["mail"] }
  def opened = get("/api/v1/mail/conversations/#{@conversation.id}").then { json }
  def told(user) = Notification.unread.where(recipient: user).order(:id).map { |n| [ n.kind, n.title ] }
  def leave = perform_enqueued_jobs(only: MailDeliveryJob)
  def written(**changes) = { to: [ HELENE ], cc: [], body: TEXT, files: [] }.merge(changes)

  def ask(**params)
    write(:post, "/reviews", **written(conversation_id: @conversation.id, reviewer_id: @lucas.id, note: "Le ton est bon ?"), **params)
    json["review"]
  end

  def ask_for_a_new_one(**params)
    write(:post, "/reviews", **written(mailbox_id: @mailbox.id, subject: "Visite de mars", reviewer_id: @lucas.id), **params)
    json["review"]
  end

  test "an answer goes to its reviewer, who corrects it, and comes back to its author who sends it" do
    review = ask
    assert_response :created
    assert_equal [ "asked", false, "Lucas Petit", "Le ton est bon ?", "Re: La cour de l'école" ],
                 [ *review.values_at("status", "held"), review.dig("reviewer", "name"), *review.values_at("note", "subject") ]
    assert_equal [ [ "mail_review", "La cour de l'école" ] ], told(@lucas)
    assert_equal [ 0, [ review["id"] ] ], [ space.dig("counts", "reviews"), space["reviews"].pluck("id") ]
    write(:post, "/reviews/#{review["id"]}/approve", **written)
    assert_equal [ 409, "not_your_turn" ], [ response.status, code ]
    write(:post, "/deliveries", **written(review_id: review["id"], seen_message_id: @conversation.latest_message.id))
    assert_equal [ 409, "not_your_turn" ], [ response.status, code ]
    ask
    assert_equal [ 409, "in_review" ], [ response.status, code ]

    enter(@lucas)
    assert_equal 1, space.dig("counts", "reviews")
    assert_equal [ true, TEXT, nil ], opened["review"].values_at("held", "body", "before")
    write(:post, "/reviews/#{review["id"]}/approve", **written(body: TEXT.sub("mars", "avril")))
    assert_equal [ "approved", false, 2 ], json["review"].values_at("status", "held", "turn")
    assert_equal [ [ "mail_reviewed", "La cour de l'école" ] ], told(@camille)
    assert_empty told(@lucas), "nobody waits for him any more"
    assert_equal 0, space.dig("counts", "reviews")

    enter(@camille)
    assert_equal 1, space.dig("counts", "reviews")
    back = opened["review"]
    assert_equal [ true, TEXT.sub("mars", "avril"), TEXT ], [ back["held"], back["body"], back.dig("before", "body") ]
    write(:post, "/deliveries", **written(body: back["body"], review_id: review["id"], seen_message_id: @conversation.latest_message.id))
    assert_response :created
    assert_nil opened["review"], "its email is leaving"
    assert_empty space["reviews"]
    leave
    assert_includes @gmail.sent.sole.text_part.decoded.force_encoding("UTF-8"), "On commence en avril."
    assert_empty MailReview.all
    assert_equal [ "done", @camille ], [ @conversation.reload.status, @conversation.assignee ]
    assert_not Notification.exists?(kind: "mail_review_sent")
  end

  test "the reviewer sends it: its author is told, and follows the conversation" do
    review = ask
    enter(@lucas)
    write(:post, "/deliveries", **written(review_id: review["id"], seen_message_id: @conversation.latest_message.id))
    leave
    assert_equal 1, @gmail.sent.size
    assert_equal [ [ "mail_review_sent", "La cour de l'école" ] ], told(@camille)
    assert_equal @camille, @conversation.reload.assignee
    assert_equal @lucas, @conversation.messages.order(:sent_at, :id).last.author
  end

  test "an email taken back in time returns to its review, as it was sent" do
    review = ask
    enter(@lucas)
    write(:post, "/deliveries", **written(body: "Bonjour,\n\nEn mai.", review_id: review["id"], seen_message_id: @conversation.latest_message.id))
    write(:delete, "/deliveries/#{json.dig("delivery", "id")}")
    assert_response :success
    assert_equal [ true, "Bonjour,\n\nEn mai.", TEXT ], [ *opened["review"].values_at("held", "body"), opened["review"].dig("before", "body") ]
    assert_empty told(@camille)
  end

  test "its author takes it back, then has it read again or gives it up" do
    review = ask
    write(:post, "/reviews/#{review["id"]}/take-back")
    assert_equal [ "taken_back", true ], json["review"].values_at("status", "held")
    assert_empty told(@lucas)
    write(:post, "/reviews/#{review["id"]}/ask", **written(body: "Autre texte", reviewer_id: @lucas.id, note: ""))
    assert_equal [ "asked", 3, nil, "Autre texte" ], json["review"].values_at("status", "turn", "note", "body")

    enter(@lucas)
    write(:post, "/reviews/#{review["id"]}/take-back")
    assert_equal [ 403, "not_yours" ], [ response.status, code ]
    write(:delete, "/reviews/#{review["id"]}")
    assert_response :conflict

    enter(@camille)
    write(:post, "/reviews/#{review["id"]}/take-back")
    write(:delete, "/reviews/#{review["id"]}")
    assert_response :no_content
    assert_nil opened["review"]
  end

  test "a new email is discussed under its review, and the discussion follows it into its conversation" do
    review = ask_for_a_new_one
    assert_response :created
    assert_equal [ @mailbox.id, nil, "Visite de mars" ], review.values_at("mailbox_id", "conversation_id", "subject")
    assert_equal [ [ "mail_review", "Visite de mars" ] ], told(@lucas)

    enter(@lucas)
    line = get("/api/v1/my/notifications").then { json["my_notifications"].values.grep(Array).flatten.find { |l| l.is_a?(Hash) && l["kind"] == "mail_review" } }
    assert_equal [ "te demande de relire", review["id"], "Wallonie" ], line.values_at("phrase", "mail_review_id", "project")
    get "/ouvrir/mail-review/#{review["id"]}"
    assert_redirected_to "/app/mail/reviews/#{review["id"]}"
    write(:post, "/reviews/#{review["id"]}/comments", body: "On propose aussi le 21 ?")
    assert_response :created
    comment = json["comment"]["id"]
    assert_equal [ [ "comment", "Visite de mars" ] ], told(@camille)
    write(:put, "/reviews/#{review["id"]}/seen")
    assert_equal 1, json["notifications_read"]

    write(:post, "/deliveries", **written(review_id: review["id"], subject: "Visite du 14 mars"))
    leave
    assert_equal [ "Visite du 14 mars", [ "helene@ecole.exemple.org" ] ], [ @gmail.sent.sole.subject, @gmail.sent.sole.to ]
    conversation = @mailbox.conversations.where.not(id: @conversation.id).sole
    assert_equal [ comment ], conversation.comments.ids
    assert_equal [ conversation.id ], Notification.where(kind: "mail_review_sent", recipient: @camille).pluck(:mail_conversation_id)
    assert_empty MailReview.all
  end

  test "the files of its author leave with it, sent by the reviewer" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.pdf", content_type: "application/pdf",
                                                  metadata: { ApiDirectUpload::MARKER => { "user_id" => @camille.id, "hub_id" => @hub.id } })
    review = ask(files: [ blob.signed_id ])
    assert_equal [ [ "plan.pdf", nil ] ], review["files"].map { |f| f.values_at("filename", "signed_id") }
    enter(@lucas)
    signed = opened["review"]["files"].sole["signed_id"]
    write(:post, "/deliveries", **written(files: [ signed ], review_id: review["id"], seen_message_id: @conversation.latest_message.id))
    perform_enqueued_jobs
    assert_equal [ "plan.pdf" ], @gmail.sent.sole.attachments.map(&:filename)
    assert_empty MailReview.all
    assert_equal "plan", MailDelivery.sole.files.sole.download, "erasing the review leaves the file of the email"
  end

  test "refusals: nobody to read it, nothing written, someone without the lens, a personal mailbox, a borrowed account" do
    ask(reviewer_id: @camille.id)
    assert_equal [ 422, "invalid_reviewer" ], [ response.status, code ]
    ask(reviewer_id: @zoe.id)
    assert_equal "invalid_reviewer", code
    ask(body: "  ")
    assert_equal "empty_body", code
    assert_empty MailReview.all

    review = ask_for_a_new_one(to: [])
    assert_response :created, "whom it goes to may be decided together"
    enter(@zoe)
    get "/api/v1/mail/reviews/#{review["id"]}"
    assert_response :forbidden
    get "/ouvrir/mail-review/#{review["id"]}"
    assert_response :not_found

    enter(@camille)
    mine = create_mailbox("camille@exemple.org", name: "Camille", owner: @camille)
    write(:post, "/reviews", **written(mailbox_id: mine.id, reviewer_id: @lucas.id))
    assert_response :not_found
  end

  test "it follows its conversation into another mailbox, and Lucas is among those a comment reaches" do
    review = ask
    Notification.delete_all
    write(:post, "/conversations/#{@conversation.id}/comments", body: "J'attends ton avis")
    assert_equal [ [ "comment", "La cour de l'école" ] ], told(@lucas)
    other = create_mailbox("academy@exemple.org", name: "Academy", color: "lime")
    write(:post, "/conversations/#{@conversation.id}/transfer", mailbox_id: other.id)
    assert_response :success
    assert_equal [ review["id"], other.id ], opened["review"].values_at("id", "mailbox_id")
  end
end
