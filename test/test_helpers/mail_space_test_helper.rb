require_relative "../support/fake_gmail"

# What the Mail space tests share: Google set up on the server, a fake Gmail
# behind every call, and a connected mailbox.
module MailSpaceTestHelper
  extend ActiveSupport::Concern

  included do
    setup do
      @mail_env = %w[GOOGLE_MAIL_CLIENT_ID GOOGLE_MAIL_CLIENT_SECRET].index_with { |k| ENV[k] }
      ENV["GOOGLE_MAIL_CLIENT_ID"] = "mail-app"
      ENV["GOOGLE_MAIL_CLIENT_SECRET"] = "hush"
      @gmail = FakeGmail.new
      Mailboxes.transport = @gmail
    end

    teardown do
      @mail_env.each { |k, v| ENV[k] = v }
      Mailboxes.transport = nil
    end
  end

  def create_mailbox(address = "wallonie@exemple.org", hub: hubs(:wallonie), **attributes)
    Mailbox.create!({ hub: hub, email_address: address, name: "Wallonie", color: "plum", status: "active", refresh_token: "1//fake",
                      history_id: "0", import_finished_at: Time.current }.merge(attributes))
  end

  def grant_mail(user, hub: hubs(:wallonie))
    InterfaceGrant.create!(user: user, hub: hub, interface: "mail", granted_by: user)
  end
end
