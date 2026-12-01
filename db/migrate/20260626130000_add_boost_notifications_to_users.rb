class AddBoostNotificationsToUsers < ActiveRecord::Migration[8.1]
  # ISC-189 — opt-in, 3h-batched boost notifications ("Notify me about new
  # boosts every 3 hours"). Off by default: boosts are deliberately quiet
  # (coherent with the calm engine, ISC-44). When on, the per-recipient 3h
  # coalescing in Recording#boost! still applies.
  def change
    add_column :users, :boost_notifications, :boolean, default: false, null: false
  end
end
