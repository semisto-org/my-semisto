require "test_helper"
require "action_mailbox/test_helper"

class EmailForwardsTest < ActionDispatch::IntegrationTest
  include ActionMailbox::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @inbox = @project.install_tool!(kind: "inbox", name: "Email Forwards", creator: @user).root_recording
  end

  test "an inbound email becomes a forward in the project inbox" do
    token = @inbox.recordable.token
    assert_difference -> { InboxForward.count }, 1 do
      receive_inbound_email_from_mail(
        to: "inbox-#{token}@in.terranova.semisto.org",
        from: "client@example.com",
        subject: "FWD: Devis jardin",
        body: "Bonjour, voici le devis."
      )
    end
    forward = Recording.where(recordable_type: "InboxForward").order(:created_at).last
    assert_equal @inbox.id, forward.parent_id
    assert_equal "Devis jardin", forward.title
  end
end
