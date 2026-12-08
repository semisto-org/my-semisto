require "test_helper"

# « Mon compte › Sur cet appareil » (v2) : l'abonnement Web Push de ce
# navigateur par l'API. À l'écran seulement, jamais en écriture sous
# impersonation, toujours sur MON compte. Personnes fictives.
class ApiPushDevicesTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/account".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  SOUS = { subscription: { endpoint: "https://push.exemple.org/abc", keys: { p256dh: "pkey", auth: "akey" } } }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")

  test "l'état dit si le serveur sait envoyer, la clé publique et mes appareils" do
    get "#{BASE}/push"
    assert_response :success
    assert_equal [ false, 0 ], [ json.dig("push", "configured"), json.dig("push", "devices") ]
    assert_includes json["push"].keys, "vapid_public_key"
  end

  test "déposer l'abonnement est idempotent ; la même adresse chez une autre personne passe à moi" do
    assert_difference -> { @user.push_subscriptions.count }, 1 do
      post "#{BASE}/push_subscriptions", params: SOUS, headers: ORIGIN, as: :json
    end
    assert_response :created
    assert_equal 1, json.dig("push", "devices")
    assert_no_difference -> { PushSubscription.count } do
      post "#{BASE}/push_subscriptions", params: SOUS, headers: ORIGIN, as: :json
    end
    assert_response :created

    PushSubscription.find_by!(endpoint: "https://push.exemple.org/abc").update!(user: users(:two))
    post "#{BASE}/push_subscriptions", params: SOUS, headers: ORIGIN, as: :json
    assert_response :created
    assert_equal @user.id, PushSubscription.find_by!(endpoint: "https://push.exemple.org/abc").user_id
  end

  test "une adresse manquante est un 422, pas un 500" do
    post "#{BASE}/push_subscriptions", params: { subscription: { keys: { p256dh: "x", auth: "y" } } }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", error_code
  end

  test "retirer ne touche que mon appareil" do
    @user.push_subscriptions.create!(endpoint: "https://push.exemple.org/a", p256dh_key: "k", auth_key: "a")
    autre = users(:two).push_subscriptions.create!(endpoint: "https://push.exemple.org/b", p256dh_key: "k", auth_key: "a")

    delete "#{BASE}/push_subscriptions", params: { endpoint: "https://push.exemple.org/b" }, headers: ORIGIN, as: :json
    assert_response :success
    assert PushSubscription.exists?(autre.id), "l'appareil d'une autre personne reste"

    delete "#{BASE}/push_subscriptions", params: { endpoint: "https://push.exemple.org/a" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 0, json.dig("push", "devices")
  end

  test "l'essai : refusé sans clés VAPID, refusé sans appareil, sinon envoyé à moi seul" do
    post "#{BASE}/push_subscriptions/test", headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_configured", error_code

    envoyes = []
    stub_singleton(WebPushService, :configured?, -> { true }) do
      post "#{BASE}/push_subscriptions/test", headers: ORIGIN, as: :json
      assert_response :unprocessable_content
      assert_equal "no_device", error_code

      @user.push_subscriptions.create!(endpoint: "https://push.exemple.org/a", p256dh_key: "k", auth_key: "a")
      stub_singleton(WebPushService, :deliver, ->(**args) { envoyes << args[:user] }) do
        post "#{BASE}/push_subscriptions/test", headers: ORIGIN, as: :json
      end
    end
    assert_response :success
    assert_equal [ @user ], envoyes
  end

  test "un jeton Bearer est refusé (écran seulement)" do
    jeton = { "Authorization" => "Bearer #{ApiToken.create!(user: @user, hub: @hub, name: "essai-#{SecureRandom.hex(3)}").raw_token}" }
    get "#{BASE}/push", headers: jeton
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
    post "#{BASE}/push_subscriptions", params: SOUS, headers: jeton, as: :json
    assert_equal [ 403, "screen_only" ], [ response.status, error_code ]
  end

  test "sous impersonation : la lecture passe, aucune écriture" do
    @user.update!(superadmin: true)
    cible = users(:two)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get "#{BASE}/push"
    assert_response :success

    post "#{BASE}/push_subscriptions", params: SOUS, headers: ORIGIN, as: :json
    assert_equal [ 403, "impersonation_refused" ], [ response.status, error_code ]
    delete "#{BASE}/push_subscriptions", params: { endpoint: "https://push.exemple.org/abc" }, headers: ORIGIN, as: :json
    assert_equal [ 403, "impersonation_refused" ], [ response.status, error_code ]
    post "#{BASE}/push_subscriptions/test", headers: ORIGIN, as: :json
    assert_equal [ 403, "impersonation_refused" ], [ response.status, error_code ]
    assert_empty cible.push_subscriptions
  end
end
