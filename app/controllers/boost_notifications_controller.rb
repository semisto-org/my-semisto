class BoostNotificationsController < ApplicationController
  before_action :require_hub

  # ISC-189 — opt-in toggle: "Notify me about new boosts every 3 hours" →
  # "Notifying you of new boosts every 3 hours". A create turns it on; a destroy
  # turns it back off. Coherent with the calm engine (ISC-44): boosts are never
  # real-time even when on — they coalesce to at most one per 3h window.
  def create
    Current.user.enable_boost_notifications!
    redirect_back fallback_location: boosts_path
  end

  def destroy
    Current.user.disable_boost_notifications!
    redirect_back fallback_location: boosts_path
  end
end
