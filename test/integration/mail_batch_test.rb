require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# The same gesture on several conversations at once (2026-12-23).
class MailBatchTest < ActionDispatch::IntegrationTest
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
    @wallonie = create_mailbox
    @academy = create_mailbox("formations@exemple.org", name: "Academy", color: "red")
    post session_path, params: { email_address: @me.email_address, password: "password" }
    post switch_hub_path(@hub)
    5.times { |i| @gmail.deliver(thread: "t#{i}", from: "Personne #{i} <p#{i}@exemple.org>") }
    Mailboxes::HistorySync.new(@wallonie).call
    @conversations = @wallonie.conversations.order(:id).to_a
  end

  test "assigns and files them together, without ringing someone fifty times" do
    batch assignee_id: @colleague.id
    assert_equal @conversations.map(&:id), json["done"]
    assert_equal [ @colleague.id ], @conversations.map { |c| c.reload.assignee_id }.uniq
    assert_equal 3, Notification.where(recipient: @colleague, kind: "assignment").count

    batch status: "done"
    perform_enqueued_jobs
    assert_equal [ [ "done", false ] ], @conversations.map { |c| [ c.reload.status, @gmail.labels(c.messages.sole.gmail_id).include?("INBOX") ] }.uniq
    batch status: "to_handle", assignee_id: nil
    assert_equal [ [ "to_handle", nil ] ], @conversations.map { |c| [ c.reload.status, c.assignee_id ] }.uniq
  end

  test "moves them together; what is refused for one does not stop the others" do
    @conversations.second.update!(mailbox: @academy)
    batch ids: [ *@conversations.map(&:id), 0 ], mailbox_id: @academy.id
    assert_equal [ 4, [ "same_mailbox", "gone" ] ], [ json["done"].size, json["refused"].map { |r| r["code"] } ]
    assert_equal [ @academy.id ], @conversations.map { |c| c.reload.mailbox_id }.uniq
    assert_equal 4, MailTransfer.moving.count
  end

  test "a gesture of the screen, on conversations of the hub" do
    batch ids: (1..101).to_a, status: "done"
    assert_equal "too_many", json["error"]["code"]
    batch status: "waiting"
    assert_equal "invalid_status", json["error"]["code"]
    elsewhere = create_mailbox("ailleurs@exemple.org", hub: hubs(:catalunya), name: "Ailleurs")
    batch mailbox_id: elsewhere.id
    assert_response :not_found
    foreign = elsewhere.conversations.create!(gmail_thread_id: "z")
    batch ids: [ foreign.id ], status: "done"
    assert_equal [ [], "to_handle" ], [ json["done"], foreign.reload.status ]

    InterfaceGrant.where(user: @me, interface: "mail").delete_all
    batch status: "done"
    assert_response :forbidden
  end

  private

  def json = response.parsed_body

  def batch(ids: @conversations.map(&:id), **change)
    post "/api/v1/mail/batch", params: { conversation_ids: ids }.merge(change), headers: ORIGIN, as: :json
  end
end
