require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"
require_relative "../support/invitation_file"

# Invited by email, answered from the Mail space, seen in the agenda (2026-12-26).
# Fictional people, fake Gmail.
class MailInvitationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 28, 9)
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @wallonie = create_mailbox
    sign_in_as_person(@me)
  end

  test "read in its email, answered to the organizer, then in the agenda" do
    invitee
    card = shown
    assert_equal [ "Visite du jardin", "2027-01-05T14:00:00+01:00", nil, true, false ], card.values_at("title", "starts_at", "answer", "answerable", "cancelled")
    assert_equal "Hélène Marchal", card["organizer"]["name"]
    assert_empty json["messages"].sole["attachments"], "the card stands for the file"
    assert_not json["conversation"]["has_attachments"]
    assert_empty agenda["invitations"]

    answer("accepted")
    assert_response :success
    assert_equal [ "accepted", @me.id, true ], json["invitation"].then { |i| [ i["answer"], i["answered_by"]["id"], i["answerable"] ] }

    email = @gmail.sent.sole
    assert_equal [ [ "helene@ecole.exemple.org" ], [ "wallonie@exemple.org" ], "Accepté : Visite du jardin" ], [ email.to, email.from, email.subject ]
    assert_equal "multipart/alternative", email.mime_type
    file = email.parts.find { |p| p.mime_type == "text/calendar" }
    assert_equal "REPLY", file.content_type_parameters["method"]
    reply = Icalendar::Calendar.parse(file.decoded.force_encoding("UTF-8")).sole
    event = reply.events.sole
    assert_equal [ "REPLY", "reunion-1@exemple.org", "mailto:helene@ecole.exemple.org" ], [ reply.ip_method.to_s, event.uid.to_s, event.organizer.to_s ]
    assert_equal [ "mailto:wallonie@exemple.org", [ "ACCEPTED" ] ], event.attendee.sole.then { |a| [ a.to_s, a.ical_params["partstat"] ] }
    assert_equal Time.utc(2027, 1, 5, 13), event.dtstart.to_time
    assert_includes email.text_part.decoded.force_encoding("UTF-8"), "a accepté l'invitation « Visite du jardin » du 5 janvier 2027 à 14:00."

    # As with any answer: it is handled, by whoever answered.
    conversation = @wallonie.conversations.sole
    assert_equal [ "done", @me, @me ], [ conversation.status, conversation.assignee, conversation.latest_message.author ]

    row = agenda["invitations"].sole
    assert_equal [ "Visite du jardin", false, "Wallonie", "/open/mail/#{conversation.id}" ], row.values_at("title", "tentative", "mailbox", "url")
    assert_equal [ "Visite du jardin" ], json["agenda"]["upcoming_invitations"]["next_week"].map { |i| i["title"] }

    answer("tentative")
    assert_equal [ true ], agenda["invitations"].map { |i| i["tentative"] }
    answer("declined")
    assert_equal "Refusé : Visite du jardin", @gmail.sent.last.subject
    assert_empty agenda["invitations"]
  end

  test "moved: it waits for another answer, unless the organizer knows it; then cancelled" do
    invitee
    answer("accepted")
    invitee(thread: "t2", sequence: 1, title: "Visite du jardin et du verger")
    assert_equal "accepted", MailInvitation.sole.answer, "at the same hour the answer holds"
    invitee(thread: "t3", sequence: 2, from: "20270106T100000", to: "20270106T110000")
    assert_nil MailInvitation.sole.answer
    assert_empty agenda["invitations"]
    invitee(thread: "t4", sequence: 3, from: "20270106T100000", to: "20270106T110000", partstat: "ACCEPTED")
    assert_equal [ "2027-01-06T10:00:00+01:00" ], agenda["invitations"].map { |i| i["starts_at"] }

    invitee(thread: "old", sequence: 1)
    assert_equal Time.utc(2027, 1, 6, 9), MailInvitation.sole.starts_at, "an older email changes nothing"

    invitee(thread: "t5", sequence: 4, kind: "CANCEL")
    assert_empty agenda["invitations"]
    assert_equal [ true, false ], shown("t5").values_at("cancelled", "answerable")
    answer("accepted")
    assert_response :conflict
  end

  test "a series stands on each of its dates, but those that were moved or cancelled" do
    invitee(more: [ "RRULE:FREQ=WEEKLY;BYDAY=TU;COUNT=6", "EXDATE;TZID=Europe/Brussels:20270112T140000" ])
    assert_equal({ "freq" => "weekly", "interval" => 1 }, shown["repeats"])
    answer("accepted")
    series = ->(first, last) { agenda(first, last)["invitations"].map { |i| i["starts_at"][0, 16] } }
    assert_equal %w[2027-01-05T14:00 2027-01-19T14:00 2027-01-26T14:00 2027-02-02T14:00 2027-02-09T14:00], series.("2027-01-01", "2027-02-28")
    invitee(thread: "one", sequence: 1, from: "20270120T100000", to: "20270120T110000", partstat: "ACCEPTED", more: [ "RECURRENCE-ID;TZID=Europe/Brussels:20270119T140000" ])
    invitee(thread: "two", sequence: 1, kind: "CANCEL", from: "20270126T140000", to: "20270126T150000", more: [ "RECURRENCE-ID;TZID=Europe/Brussels:20270126T140000" ])
    assert_equal %w[2027-01-05T14:00 2027-01-20T10:00 2027-02-02T14:00 2027-02-09T14:00], series.("2027-01-01", "2027-02-28")

    travel_to Time.zone.local(2027, 1, 30, 9)
    assert_equal [ "2027-02-02T14:00:00+01:00", false ], shown.values_at("starts_at", "past"), "the card speaks of the next date"
  end

  test "the agenda of those who open the mailbox, and of nobody else" do
    invitee
    answer("accepted")
    mine = create_mailbox("camille@exemple.org", name: "Ma boîte", owner: @me)
    invitation(mine, uid: "perso", title: "Rendez-vous", answer: "accepted")
    assert_equal [ "Rendez-vous", "Visite du jardin" ], agenda["invitations"].map { |i| i["title"] }.sort
    assert_equal [ "Rendez-vous", "Visite du jardin" ], agenda(scope: "moi")["invitations"].map { |i| i["title"] }.sort
    assert_equal [ "Rendez-vous" ], agenda(q: "rendez")["invitations"].map { |i| i["title"] }
    [ { show: "tasks" }, { person_id: @colleague.id }, { starred: 1 }, { period: "year" } ].each { |filter| assert_empty agenda(**filter)["invitations"], filter.inspect }

    sign_in_as_person(@colleague)
    assert_equal [ "Visite du jardin" ], agenda["invitations"].map { |i| i["title"] }
    assert_empty agenda(scope: "moi")["invitations"], "someone else goes"
    InterfaceGrant.where(user: @colleague, interface: "mail").delete_all
    assert_empty agenda["invitations"]

    token = ->(scopes) { ApiToken.create!(user: @me, hub: @hub, name: scopes.join, scopes: scopes).raw_token }
    reset!
    { %w[projecto] => 0, %w[projecto mail] => 2 }.each do |scopes, count|
      get "/api/v1/agenda", params: { start: "2027-01-04", end: "2027-01-10", show: "events" }, headers: { "Authorization" => "Bearer #{token.(scopes)}", "X-Hub-Id" => @hub.id.to_s }
      assert_equal count, json["agenda"]["invitations"].size, scopes.inspect
    end
  end

  test "what our own agenda sent is shown there once, and the card leads to it" do
    event = Recording.create!(bucket: Project.create!(hub: @hub, name: "Équipe", kind: "circle", creator: @me), creator: @me, title: "Réunion d'équipe",
                              recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 1, 5, 14), ends_at: Time.zone.local(2027, 1, 5, 15)))
    event.recordable.update_columns(google_event_id: "abc123")
    invitee(uid: "abc123@google.com", partstat: "ACCEPTED") # garde-donnees: ok, a Google event id, nobody's address
    assert_equal "/open/recording/#{event.id}", shown["event_url"]
    assert_empty agenda["invitations"]
  end

  test "only the screen answers, in one's own name, and Google's refusal is said" do
    invitee
    id = MailInvitation.sole.id
    post "/api/v1/mail/invitations/#{id}/answer", params: { answer: "accepted" }, as: :json
    assert_response :forbidden
    answer("maybe")
    assert_response :unprocessable_content
    @gmail.sending_error = Mailboxes::ApiError.new("500", code: "backendError", http_status: 500)
    answer("accepted")
    assert_response :bad_gateway
    assert_equal [ "not_sent", nil ], [ json["error"]["code"], MailInvitation.sole.answer ]
    @gmail.sending_error = nil
    MailInvitation.sole.update!(organizer_email: "wallonie@exemple.org")
    assert_not shown["answerable"], "it is ours"
    other = invitation(create_mailbox("lucas@exemple.org", name: "Ma boîte", owner: @colleague))
    answer("accepted", id: other.id)
    assert_response :not_found
  end

  test "the invitations received before are read once; deleted, the email leaves its meeting in the agenda" do
    @wallonie.update!(invitations_read_at: Time.current)
    invitee
    MailInvitation.delete_all
    MailAttachment.update_all(inline: false)
    @wallonie.update!(invitations_read_at: nil)
    2.times { sync }
    assert_equal 1, @gmail.requests.count { |r| r.start_with?("messages/") }
    assert_equal [ nil, [] ], [ shown["answer"], json["messages"].sole["attachments"] ]

    answer("accepted")
    @wallonie.conversations.sole.destroy!
    assert_equal [ [ "Visite du jardin", nil ] ], agenda["invitations"].map { |i| i.values_at("title", "url") }
  end

  private

  def sign_in_as_person(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
    post switch_hub_path(@hub)
  end

  def invitee(thread: "t", **facts)
    calendar = InvitationFile.text(**facts)
    @gmail.deliver(thread: thread, subject: "Invitation : Visite du jardin", text: "Tu es invité", calendar: calendar, at: Time.current)
    sync
  end

  def sync = Mailboxes::HistorySync.new(@wallonie.reload).call

  def invitation(mailbox, uid: "autre", title: "Autre", answer: nil)
    MailInvitation.create!(mailbox: mailbox, uid: uid, title: title, answer: answer, organizer_email: "odile@exemple.org", time_zone: "Europe/Brussels",
                           starts_at: Time.zone.local(2027, 1, 7, 9), ends_at: Time.zone.local(2027, 1, 7, 10))
  end

  def shown(thread = "t")
    get "/api/v1/mail/conversations/#{@wallonie.conversations.find_by!(gmail_thread_id: MailInvitation.first.mail_message&.mail_conversation&.gmail_thread_id || thread).id}"
    json["messages"].flat_map { |m| m["invitations"] }.first
  end

  def answer(value, id: MailInvitation.first.id)
    post "/api/v1/mail/invitations/#{id}/answer", params: { answer: value }, headers: ORIGIN, as: :json
  end

  def agenda(first = "2027-01-04", last = "2027-01-10", **filters)
    get "/api/v1/agenda", params: { start: first, end: last, **filters }
    assert_response :success
    json["agenda"]
  end

  def json = response.parsed_body
end
