require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# The drafts of the Mail space (2026-12-24): Claude leaves one, a person reads it,
# corrects it, sends it or throws it away. Those of Gmail follow. Fictional people,
# fake Gmail.
class MailDraftsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  HELENE = { name: "Hélène Marchal", email: "helene@ecole.exemple.org" }.freeze
  TEXT = "Bonjour Hélène,\n\nOn commence en mars.\n\nCamille".freeze

  setup do
    @hub = hubs(:wallonie)
    @camille = users(:one)
    @lucas = users(:two)
    [ @camille, @lucas ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @camille.update!(first_name: "Camille", last_name: "Renard")
    @lucas.update!(first_name: "Lucas", last_name: "Petit")
    @mailbox = create_mailbox
    @gmail.sender_name = "Semisto Wallonie"
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", to: "wallonie@exemple.org", subject: "La cour de l'école", text: "On commence quand ?", at: 1.hour.ago)
    sync
    @conversation = @mailbox.conversations.first!
    @token = token_of(@camille)
    enter(@camille)
  end

  def token_of(user, scopes: %w[mail]) = ApiToken.create!(user: user, hub: @hub, name: "Claude #{SecureRandom.hex(3)}", scopes: scopes).raw_token
  def sync = Mailboxes::HistorySync.new(@mailbox.reload).call
  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")
  def write(verb, path, **params) = public_send(verb, "/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def drafts = get("/api/v1/mail").then { json["mail"]["drafts"] }
  def opened = get("/api/v1/mail/conversations/#{@conversation.id}").then { json["drafts"] }

  # The jobs, then those they ask for.
  def settle = 2.times { perform_enqueued_jobs }

  def answer_of_claude(**params)
    reset!
    post "/api/v1/mail/drafts", params: { conversation_id: @conversation.id, body: TEXT }.merge(params), headers: { "Authorization" => "Bearer #{@token}" }, as: :json
    assert_response :created
    json["draft"].tap { enter(@camille) }
  end

  test "Claude leaves an answer: it waits in the mailbox, for whoever opens it, and nothing leaves" do
    draft = answer_of_claude
    assert_equal [ "claude", 1, "Re: La cour de l'école", TEXT, nil ], draft.values_at("source", "version", "subject", "body", "gmail_only")
    assert_equal [ "helene@ecole.exemple.org" ], draft["to"].pluck("email")
    assert_equal "http://www.example.com/app/mail/drafts/#{draft["id"]}", draft["url"]
    assert_equal "Camille Renard", draft.dig("author", "name")
    perform_enqueued_jobs
    assert_empty @gmail.sent

    assert_equal [ draft["id"] ], drafts.pluck("id")
    assert_equal [ draft["id"] ], opened.pluck("id")
    enter(@lucas)
    assert_equal [ draft["id"] ], drafts.pluck("id")
  end

  test "a new email says its mailbox, its people and its subject" do
    reset!
    post "/api/v1/mail/drafts", params: { mailbox_id: @mailbox.id, to: [ HELENE ], subject: "Visite de mars", body: TEXT }, headers: { "Authorization" => "Bearer #{@token}" }, as: :json
    assert_response :created
    assert_equal [ @mailbox.id, nil, "Visite de mars" ], json["draft"].values_at("mailbox_id", "conversation_id", "subject")
  end

  test "a token without Mail reaches nothing, and a token never sends nor throws away" do
    draft = answer_of_claude
    bearer = ->(t) { { "Authorization" => "Bearer #{t}" } }
    reset!
    post "/api/v1/mail/drafts", params: { conversation_id: @conversation.id, body: TEXT }, headers: bearer.(token_of(@camille, scopes: %w[projecto])), as: :json
    assert_equal [ 403, "insufficient_scope" ], [ response.status, code ]
    delete "/api/v1/mail/drafts/#{draft["id"]}", headers: bearer.(@token)
    assert_response :forbidden
    post "/api/v1/mail/deliveries", params: { draft_id: draft["id"], draft_version: 1, to: [ HELENE ], body: TEXT }, headers: bearer.(@token), as: :json
    assert_response :forbidden
    assert MailDraft.standing.exists?(draft["id"])
  end

  test "Claude corrects its own draft when asked, never a colleague's nor one of Gmail" do
    draft = answer_of_claude
    bearer = { "Authorization" => "Bearer #{@token}" }
    reset!
    patch "/api/v1/mail/drafts/#{draft["id"]}", params: { body: "Plus court." }, headers: bearer, as: :json
    assert_response :success
    assert_equal [ 2, "Plus court.", [ "helene@ecole.exemple.org" ] ], [ json["draft"]["version"], json["draft"]["body"], json["draft"]["to"].pluck("email") ]

    patch "/api/v1/mail/drafts/#{draft["id"]}", params: { body: "Encore." }, headers: { "Authorization" => "Bearer #{token_of(@lucas)}" }, as: :json
    assert_equal [ 403, "not_yours" ], [ response.status, code ]
    @gmail.draft(to: "helene@ecole.exemple.org", subject: "Essai", text: "Bonjour")
    sync
    patch "/api/v1/mail/drafts/#{MailDraft.last.id}", params: { body: "Encore." }, headers: bearer, as: :json
    assert_equal "not_yours", code
  end

  test "one corrects it on the screen; two writers never erase each other" do
    id = answer_of_claude["id"]
    write :patch, "/drafts/#{id}", version: 1, to: [ HELENE ], cc: [], body: "On commence en avril.", files: []
    assert_response :success
    write :patch, "/drafts/#{id}", version: 1, body: "Autre chose."
    assert_equal [ 409, "draft_changed" ], [ response.status, code ]
    assert_equal "On commence en avril.", MailDraft.find(id).body_text
    write :patch, "/drafts/#{id}", version: 2, body: ""
    assert_response :success, "an emptied text is still a draft"
  end

  test "it is sent as it was reread, waits out of sight, and comes back when taken back" do
    id = answer_of_claude["id"]
    send_it = -> { write :post, "/deliveries", draft_id: id, draft_version: MailDraft.find(id).version, seen_message_id: @conversation.latest_message.id, to: [ HELENE ], cc: [], body: "Relu.", files: [] }
    send_it.call
    assert_response :created
    assert_equal({ "id" => id, "version" => 2 }, json["delivery"]["draft"])
    assert_empty drafts
    write :patch, "/drafts/#{id}", version: 2, body: "Trop tard"
    assert_equal "gone", code

    write :delete, "/deliveries/#{MailDelivery.last.id}"
    assert_equal [ [ id, "Relu." ] ], drafts.map { |d| d.values_at("id", "body") }

    send_it.call
    settle
    assert_equal "Relu.", (@gmail.sent.sole.text_part || @gmail.sent.sole).decoded.strip.lines.first.strip
    assert_not MailDraft.exists?(id)
    assert_empty drafts
  end

  test "thrown away, one may still change one's mind" do
    id = answer_of_claude["id"]
    write :delete, "/drafts/#{id}"
    assert_response :no_content
    assert_empty drafts
    write :post, "/drafts/#{id}/restore"
    assert_equal [ id ], drafts.pluck("id")
    perform_enqueued_jobs
    assert MailDraft.exists?(id)

    write :delete, "/drafts/#{id}"
    perform_enqueued_jobs
    assert_not MailDraft.exists?(id)
  end

  test "given to a colleague to read, it becomes a review" do
    id = answer_of_claude["id"]
    write :post, "/reviews", draft_id: id, draft_version: 1, conversation_id: @conversation.id, reviewer_id: @lucas.id, to: [ HELENE ], cc: [], body: TEXT, files: []
    assert_response :created
    assert_empty drafts
    assert_equal TEXT, MailReview.last.body_text
  end

  test "a draft left in Gmail, answer or new email, appears with its files" do
    answer = @gmail.draft(thread: "t", to: "Hélène Marchal <helene@ecole.exemple.org>", subject: "Re: La cour de l'école", text: "Bonjour,\n\nEn mars.", headers: { "References" => "<m1@exemple.org>" },
                                       attachments: [ { filename: "plan.pdf" } ])
    @gmail.draft(to: "Hélène <helene@ecole.exemple.org>", subject: "Visite", text: "", html: %(<p>Voir <a href="https://exemple.org/plan">le plan</a></p>))
    sync
    found = drafts.index_by { |d| d["subject"] }
    reply = found.fetch("Re: La cour de l'école")
    assert_equal [ "gmail", @conversation.id, "Bonjour,\n\nEn mars.", [ "plan.pdf" ] ], [ *reply.values_at("source", "conversation_id", "body"), reply["files"].pluck("filename") ]
    assert_equal [ nil, @mailbox.id ], found.fetch("Visite").values_at("conversation_id", "mailbox_id")
    assert_equal 1, @conversation.reload.messages.visible.count

    # Written again there, it follows; thrown away there, it goes.
    @gmail.draft(answer, thread: "t", to: "helene@ecole.exemple.org", subject: "Re: La cour de l'école", text: "En avril.")
    sync
    assert_equal [ [ "En avril.", 2 ] ], opened.map { |d| d.values_at("body", "version") }
    @gmail.drop_draft(answer)
    sync
    assert_empty opened
  end

  test "corrected here, Gmail's follows; changed there meanwhile, none is lost" do
    gmail_id = @gmail.draft(to: "helene@ecole.exemple.org", subject: "Visite", text: "Bonjour")
    sync
    draft = MailDraft.last
    write :patch, "/drafts/#{draft.id}", version: 1, body: "Bonjour Hélène"
    perform_enqueued_jobs
    text = -> { Mailboxes::MessageParser.new(@gmail.message(@gmail.drafts[gmail_id])).text.strip }
    assert_equal "Bonjour Hélène", text.call
    sync
    assert_equal [ [ draft.id, 2 ] ], drafts.map { |d| d.values_at("id", "version") }

    write :patch, "/drafts/#{draft.id}", version: 2, body: "Écrit ici"
    @gmail.draft(gmail_id, to: "helene@ecole.exemple.org", subject: "Visite", text: "Écrit là-bas")
    perform_enqueued_jobs
    sync
    assert_equal [ "Écrit ici", "Écrit là-bas" ], drafts.pluck("body").sort
    assert_equal "Écrit là-bas", text.call
  end

  test "bold and lists come from Gmail with the draft, without the email it answers, and go back there" do
    history = %(<div class="gmail_quote"><div class="gmail_attr">Le jeu. 24 déc. 2026 à 10:00, Hélène Marchal &lt;helene@ecole.exemple.org&gt; a écrit :<br></div><blockquote class="gmail_quote">On commence quand ?</blockquote></div>)
    gmail_id = @gmail.draft(to: "helene@ecole.exemple.org", subject: "Visite", text: "Prends *ceci* :\n\n   - des bottes", html: %(<div dir="ltr">Prends <b>ceci</b> :<ul><li>des bottes</li></ul></div><br>#{history}))
    sync
    draft = drafts.sole
    assert_equal "Prends **ceci** :\n- des bottes", draft["body"]

    write :patch, "/drafts/#{draft["id"]}", version: 1, body: "Prends **ceci** :\n1. des *bottes*"
    perform_enqueued_jobs
    assert_match %r{<b>ceci</b>.*<ol [^>]+><li>des <i>bottes</i></li></ol>}m, Mailboxes::MessageParser.new(@gmail.message(@gmail.drafts[gmail_id])).html
  end

  test "pictures pasted in Gmail come with the draft, each under its own name, and go back there" do
    pasted = [ { filename: "image.png", type: "image/png", content_id: "ii_1" }, { filename: "image.png", type: "image/png", content_id: "ii_2" },
               { filename: "logo.png", type: "image/png", content_id: "ii_3" }, { filename: "plan.pdf" } ]
    gmail_id = @gmail.draft(to: "helene@ecole.exemple.org", subject: "Visite", text: "", attachments: pasted,
                            html: %(<div>Avant :</div><div><img src="cid:ii_1" width="300"></div><div>Après : <img src="cid:ii_2"><br></div><blockquote type="cite"><img src="cid:ii_3"></blockquote>))
    sync
    draft = drafts.sole
    assert_equal "Avant :\n![image.png](attached 300)\nAprès : ![image-2.png](attached)", draft["body"]
    assert_equal %w[image.png image-2.png plan.pdf], draft["files"].pluck("filename")

    write :patch, "/drafts/#{draft["id"]}", version: 1, body: "Seulement :\n![image-2.png](attached)", files: draft["files"].drop(1).pluck("signed_id")
    perform_enqueued_jobs
    assert_match(/Seulement.*<img src="cid:/m, Mailboxes::MessageParser.new(@gmail.message(@gmail.drafts[gmail_id])).html)
  end

  test "sent or thrown away here, it leaves Gmail too" do
    @gmail.draft("a", to: "helene@ecole.exemple.org", subject: "Un", text: "Bonjour")
    @gmail.draft("b", to: "helene@ecole.exemple.org", subject: "Deux", text: "Bonjour")
    sync
    one, two = %w[a b].map { |id| MailDraft.find_by!(gmail_draft_id: id) }
    write :delete, "/drafts/#{one.id}"
    write :post, "/deliveries", draft_id: two.id, draft_version: 1, mailbox_id: @mailbox.id, to: [ HELENE ], cc: [], subject: "Deux", body: "Bonjour", files: []
    assert_response :created
    settle
    assert_equal 1, @gmail.sent.size
    assert_empty @gmail.drafts
    assert_equal 0, MailDraft.count
  end

  test "hidden recipients come from Gmail with the draft, and stay hidden when it leaves" do
    gmail_id = @gmail.draft(to: "wallonie@exemple.org", subject: "Visite", text: "Bonjour", headers: { "Bcc" => "Lucas <lucas@exemple.org>, odile@exemple.org" })
    sync
    draft = drafts.sole
    assert_equal [ nil, %w[lucas@exemple.org odile@exemple.org] ], [ draft["gmail_only"], draft["bcc"].pluck("email") ]

    write :patch, "/drafts/#{draft["id"]}", version: 1, body: "Bonjour à tous"
    perform_enqueued_jobs
    assert_match(/lucas@exemple.org.*odile@exemple.org/, @gmail.message(@gmail.drafts[gmail_id]).dig("payload", "headers").find { |h| h["name"] == "Bcc" }["value"])

    write :post, "/deliveries", draft_id: draft["id"], draft_version: 2, mailbox_id: @mailbox.id, to: draft["to"], bcc: draft["bcc"], subject: "Visite", body: "Bonjour à tous", files: []
    assert_response :created
    settle
    assert_equal %w[lucas@exemple.org odile@exemple.org], @gmail.sent.sole.bcc
  end

  test "a draft brought before hidden recipients were kept is read again" do
    @gmail.draft(to: "helene@ecole.exemple.org", subject: "Visite", text: "Bonjour", headers: { "Bcc" => "lucas@exemple.org" })
    sync
    MailDraft.last.update_columns(gmail_only: "hidden_recipients", bcc_people: [])
    sync
    assert_equal [ [ nil, [ "lucas@exemple.org" ] ] ], drafts.map { |d| [ d["gmail_only"], d["bcc"].pluck("email") ] }
    asked = @gmail.requests.count("drafts")
    sync
    assert_equal asked, @gmail.requests.count("drafts")
  end

  test "files too heavy for an email from here: that one is finished in Gmail" do
    @gmail.draft(to: "helene@ecole.exemple.org", subject: "Visite", text: "Bonjour", attachments: [ { filename: "plan.pdf", size: 19.megabytes } ])
    sync
    draft = drafts.sole
    assert_equal "too_large", draft["gmail_only"]
    write :patch, "/drafts/#{draft["id"]}", version: 1, body: "Autre"
    assert_equal "finish_in_gmail", code
    write :post, "/deliveries", draft_id: draft["id"], draft_version: 1, mailbox_id: @mailbox.id, to: [ HELENE ], subject: "Visite", body: "Autre", files: []
    assert_equal "finish_in_gmail", code
  end

  test "in the personal mailbox, a draft is its owner's alone, and stays theirs when the conversation is shared" do
    mine = create_mailbox("camille@exemple.org", owner: @camille)
    @gmail.deliver(thread: "p", from: "Hélène Marchal <helene@ecole.exemple.org>", to: "camille@exemple.org", subject: "Pour toi")
    Mailboxes::HistorySync.new(mine.reload).call
    @conversation = mine.conversations.find_by!(gmail_thread_id: "p")
    draft = answer_of_claude
    enter(@lucas)
    assert_empty drafts
    get "/api/v1/mail/drafts/#{draft["id"]}"
    assert_response :not_found

    MailTransfer.start!(@conversation, to: @mailbox, by: @camille)
    kept = MailDraft.find(draft["id"])
    assert_equal [ nil, mine, "Re: Pour toi" ], [ kept.mail_conversation, kept.mailbox, kept.subject ]
  end
end
