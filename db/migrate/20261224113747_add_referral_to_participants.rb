# « Comment as-tu connu cette formation ? » (Michael, 2026-12-24), asked on every
# Academy registration form. NULL channels = never asked (manual entry, companion,
# or registered before this question existed); [] = asked, left unanswered.
class AddReferralToParticipants < ActiveRecord::Migration[8.1]
  def change
    add_column :participants, :referral_channels, :string, array: true
    add_column :participants, :referral_other, :string, default: "", null: false
  end
end
