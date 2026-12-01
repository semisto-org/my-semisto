require "test_helper"

# ISC-13 (server side) — when VAPID is configured the app emits a signed Web Push
# to each of the user's subscriptions; without keys it degrades gracefully.
class WebPushServiceTest < ActiveSupport::TestCase
  def stub_cm(obj, name, impl)
    sc = obj.singleton_class
    original = sc.instance_method(name)
    sc.send(:define_method, name) { |*a, **k| impl.call(*a, **k) }
    yield
  ensure
    sc.send(:define_method, name, original)
  end

  setup do
    @user = users(:one)
    @user.push_subscriptions.create!(endpoint: "https://push.example/abc", p256dh_key: "p256", auth_key: "auth")
  end

  test "no-op (and no error) when VAPID keys are absent" do
    ENV.delete("VAPID_PUBLIC_KEY")
    ENV.delete("VAPID_PRIVATE_KEY")
    assert_equal :not_configured, WebPushService.deliver(user: @user, title: "T", body: "B")
  end

  test "sends a signed push to each subscription when VAPID is configured" do
    ENV["VAPID_PUBLIC_KEY"] = "pub"
    ENV["VAPID_PRIVATE_KEY"] = "priv"
    sent = []
    stub_cm(WebPush, :payload_send, ->(**kw) { sent << kw }) do
      assert_equal :sent, WebPushService.deliver(user: @user, title: "Hey", body: "Coucou", path: "/notifications")
    end
    assert_equal 1, sent.size
    assert_equal "https://push.example/abc", sent.first[:endpoint]
    assert_equal "pub", sent.first[:vapid][:public_key]
    assert_match "Coucou", sent.first[:message]
  ensure
    ENV.delete("VAPID_PUBLIC_KEY")
    ENV.delete("VAPID_PRIVATE_KEY")
  end

  test "drops a subscription the push service declares gone, keeps the others" do
    ENV["VAPID_PUBLIC_KEY"] = "pub"
    ENV["VAPID_PRIVATE_KEY"] = "priv"
    vivant = @user.push_subscriptions.create!(endpoint: "https://push.example/vivant", p256dh_key: "p", auth_key: "a")
    reponse = Struct.new(:body).new("")
    impl = lambda do |**kw|
      raise WebPush::ExpiredSubscription.new(reponse, "push.example") if kw[:endpoint] == "https://push.example/abc"
      raise WebPush::PushServiceError.new(reponse, "push.example")
    end
    stub_cm(WebPush, :payload_send, impl) do
      assert_equal :sent, WebPushService.deliver(user: @user, title: "Hey", body: "Coucou")
    end
    assert_equal [ vivant.endpoint ], @user.push_subscriptions.reload.pluck(:endpoint),
                 "un 410 retire l'abonnement ; une panne passagère (5xx) le garde"
  ensure
    ENV.delete("VAPID_PUBLIC_KEY")
    ENV.delete("VAPID_PRIVATE_KEY")
  end
end
