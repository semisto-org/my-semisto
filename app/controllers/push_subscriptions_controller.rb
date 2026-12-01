class PushSubscriptionsController < ApplicationController
  before_action :require_hub

  # Stores a browser Push API subscription (sent as JSON by the Stimulus controller).
  def create
    sub = params.require(:subscription)
    record = Current.user.push_subscriptions.find_or_initialize_by(endpoint: sub[:endpoint])
    record.update!(p256dh_key: sub.dig(:keys, :p256dh), auth_key: sub.dig(:keys, :auth))
    head :created
  end
end
