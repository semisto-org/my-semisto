require "test_helper"

class PushSubscriptionsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "store a browser push subscription" do
    assert_difference -> { PushSubscription.count }, 1 do
      post push_subscriptions_path, params: {
        subscription: { endpoint: "https://push.example.com/abc", keys: { p256dh: "pkey", auth: "akey" } }
      }
    end
    assert_response :created
    sub = @user.push_subscriptions.last
    assert_equal "https://push.example.com/abc", sub.endpoint
    assert_equal "pkey", sub.p256dh_key
  end

  test "WebPushService is a graceful no-op without VAPID keys" do
    assert_not WebPushService.configured?
    assert_equal :not_configured, WebPushService.deliver(user: @user, title: "Hi", body: "Test")
  end
end
