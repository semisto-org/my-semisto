class BackfillContactRecordings < ActiveRecord::Migration[8.1]
  # Contact became a Recordable — give every pre-existing contact its Recording
  # (bucket = its hub's HQ project, creator = oldest admin / any hub user). Idempotent.
  def up
    say_with_time "Backfilling Recordings for existing contacts" do
      Contact.find_each do |contact|
        next if Recording.exists?(recordable_type: "Contact", recordable_id: contact.id)

        hub = contact.hub
        creator = hub.memberships.where(role: "admin").order(:created_at).first&.user || hub.users.first
        next unless creator # cannot attribute a recording without a user

        bucket = hub.hq_project || hub.ensure_hq!(creator)
        Recording.create!(bucket: bucket, creator: creator, recordable: contact, title: contact.display_name)
      end
    end
  end

  def down
    Recording.where(recordable_type: "Contact").delete_all
  end
end
