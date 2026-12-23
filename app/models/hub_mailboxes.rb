# What the settings screen « Boîtes mail » reads: the hub's shared mailboxes,
# whether Google is set up on the server, and who opens the Mail lens. Never
# anything about a mailbox's token.
class HubMailboxes
  def initialize(hub:)
    @hub = hub
  end

  def as_json(*)
    {
      available: Mailboxes::Config.available?,
      colors: Mailbox::COLORS,
      mailboxes: @hub.mailboxes.ordered.includes(:connected_by).map { |mailbox| self.class.mailbox(mailbox) },
      people: people
    }
  end

  def self.mailbox(mailbox)
    {
      id: mailbox.id, email_address: mailbox.email_address, name: mailbox.name, color: mailbox.color, status: mailbox.status,
      connected_by: mailbox.connected_by&.display_name, synced_at: mailbox.synced_at&.iso8601,
      import: { finished: mailbox.import_finished?, count: mailbox.import_count, total: mailbox.import_total }
    }
  end

  private

  def people
    User.where(id: InterfaceGrant.for_interface("mail").where(hub: @hub).select(:user_id)).par_nom.map { |u| { id: u.id, name: u.display_name } }
  end
end
