# The delay before the first contact, for the CRM dashboard (lot 4, 2026-12-24):
# the first call, meeting, email or visit tied to the request, or the moment it
# left « Nouvelle ». Requests already open take what their exchanges tell.
class AddFirstContactAtToContactRequests < ActiveRecord::Migration[8.1]
  def up
    add_column :contact_requests, :first_contact_at, :datetime
    execute <<~SQL
      UPDATE contact_requests r SET first_contact_at = x.at
      FROM (SELECT contact_request_id, MIN(occurred_at) AS at FROM contact_interactions
            WHERE contact_request_id IS NOT NULL AND kind <> 'note' GROUP BY contact_request_id) x
      WHERE x.contact_request_id = r.id
    SQL
    execute <<~SQL
      UPDATE contact_requests SET first_contact_at = COALESCE(offer_sent_at, closed_at, updated_at)
      WHERE first_contact_at IS NULL AND status <> 'new'
    SQL
  end

  def down
    remove_column :contact_requests, :first_contact_at
  end
end
