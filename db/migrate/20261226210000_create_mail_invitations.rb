# What a calendar invitation received by email says, and what was answered to it.
# One line per meeting and per mailbox: a later email about the same meeting
# (another hour, a cancellation) changes it.
class CreateMailInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_invitations do |t|
      t.references :mailbox, null: false, index: false, foreign_key: { on_delete: :cascade }
      # The latest email about it. The meeting outlives the email.
      t.references :mail_message, foreign_key: { on_delete: :nullify }
      t.string :uid, null: false
      # Which date of a series it is about; empty: the meeting, or the whole series.
      t.string :recurrence_id, null: false, default: ""
      t.integer :sequence, null: false, default: 0
      t.datetime :stamped_at
      t.boolean :cancelled, null: false, default: false
      t.string :title
      t.string :location
      t.string :video_url
      t.string :organizer_name
      t.string :organizer_email
      # The address it was sent to, as the organizer knows it.
      t.string :attendee_email
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.boolean :all_day, null: false, default: false
      t.string :time_zone, null: false
      t.string :rrule
      t.datetime :excluded_dates, array: true, null: false, default: []
      t.string :answer
      t.references :answered_by, index: false, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :answered_at
      t.timestamps
    end
    add_index :mail_invitations, %i[mailbox_id uid recurrence_id], unique: true
    # Whether the invitations of the last weeks were read, for a mailbox connected before this.
    add_column :mailboxes, :invitations_read_at, :datetime
  end
end
