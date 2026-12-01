# 2026-10-28 — l'invitation à rejoindre l'annuaire (espace membres) se met en
# veille : « Plus tard » la fait taire un mois, puis elle revient.
class AddDirectoryInviteSnoozedAtToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :directory_invite_snoozed_at, :datetime
  end
end
