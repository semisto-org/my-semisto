require "test_helper"

# « Compte et réglages » v2 : la lecture GET /api/v1/account porte ce que
# l'écran montre (les choix et leurs libellés, l'avatar, la phrase de
# l'absence, le silence), et rien sur personne d'autre que le porteur.
class ApiAccountPageTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @user, hub: @hub, name: "compte-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "la lecture porte les choix de l'écran, avec leurs libellés" do
    get "/api/v1/account", headers: @auth
    assert_response :success
    choices = json["choices"]
    assert_includes choices["locales"], { "key" => "fr", "label" => "Français" }
    assert_equal %w[24h 12h], choices["time_formats"].map { |f| f["key"] }
    assert_match(/\A\d{1,2}:\d{2}( [AP]M)?\z/, choices["time_formats"].last["preview"])
    assert_equal ActiveSupport::TimeZone.all.size, choices["timezones"].size
    assert(choices["timezones"].all? { |z| ActiveSupport::TimeZone::MAPPING.key?(z["key"]) })
    assert_equal({ "key" => 2, "label" => "Février" }, choices["months"][1])
    assert_equal User::NOTIFICATION_SCOPES, choices["notification_scopes"].map { |s| s["key"] }
    assert_equal User::MUTABLE_NOTIFICATION_KINDS, choices["notification_kinds"].map { |k| k["key"] }
    assert_equal [ 1, 2, 3, 4, 5, 6, 0 ], choices["days"].map { |d| d["key"] }
    assert_equal "Dim", choices["days"].last["label"]
  end

  test "l'avatar, l'absence et le silence se lisent comme à l'écran v1" do
    @user.update!(away_from: Date.current, away_until: Date.current + 3, notifications_silenced_at: Time.current)
    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")

    get "/api/v1/account", headers: @auth
    assert_response :success
    account = json["account"]
    assert_equal @user.email_address, account["email"]
    assert account["avatar"]
    assert_match %r{\A/rails/active_storage/}, account["avatar_url"]
    assert_equal I18n.t("account.away.current", from: I18n.l(Date.current, format: :long), until: I18n.l(Date.current + 3, format: :long)), account.dig("away", "text")
    assert account["notifications_silenced"]

    @user.update!(away_from: Date.current + 10, away_until: Date.current + 12, notifications_silenced_at: nil)
    @user.avatar.purge
    get "/api/v1/account", headers: @auth
    account = json["account"]
    assert_nil account["avatar_url"]
    assert_match(/\AAbsence prévue du /, account.dig("away", "text"))
    assert_not account["notifications_silenced"]
  end

  test "sans absence, pas de phrase ; sans jeton, rien" do
    get "/api/v1/account", headers: @auth
    assert_nil json.dig("account", "away", "text")

    get "/api/v1/account"
    assert_response :unauthorized
  end
end
