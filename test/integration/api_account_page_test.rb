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
    # Without the Academy or the Mail lens, their boxes are not shown.
    assert_equal User::MUTABLE_NOTIFICATION_KINDS - %w[registration mail_message mail_received], choices["notification_kinds"].map { |k| k["key"] }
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

  # #747 : le ratio facturé/bénévole du profil v1, sur l'année en cours : mes
  # heures seulement, ni celles d'un autre, ni celles d'avant le 1er janvier,
  # ni celles d'un projet sans suivi du temps.
  test "le ratio facturé/bénévole de l'année se lit avec le compte" do
    the_project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user, time_tracking_enabled: true)
    the_project.project_memberships.find_or_create_by!(user: @user)
    without_followed = Project.create!(hub: @hub, name: "Sans suivi", kind: "circle", creator: @user, time_tracking_enabled: false)
    without_followed.project_memberships.find_or_create_by!(user: @user)
    hour = lambda do |hours:, billable:, project: the_project, user: @user, worked_on: Date.current, rate_cents: nil, beyond_package: false|
      Recording.compose!(bucket: project, creator: user, parent: nil, title: "temps",
                         recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on,
                                                   rate_cents: rate_cents, beyond_package: beyond_package))
    end
    hour.(hours: 5, billable: true, rate_cents: 5_000)
    hour.(hours: 1, billable: true, beyond_package: true)
    hour.(hours: 2, billable: false)
    hour.(hours: 40, billable: false, worked_on: Date.current.beginning_of_year - 1)
    hour.(hours: 40, billable: false, project: without_followed)
    hour.(hours: 40, billable: false, user: users(:two))

    get "/api/v1/account", headers: @auth
    assert_response :success
    r = json["timesheet_ratio"]
    assert_equal Date.current.beginning_of_year.iso8601, r["from"]
    assert_equal 75, r["share"]
    assert_equal [ 8.0, 5.0, 1.0, 2.0, 6.0 ], r.values_at("total_hours", "within_package_hours", "beyond_package_hours", "volunteer_hours", "billable_hours")
    assert_equal [ 25_000, 5.0 ], r.values_at("value_cents", "valued_hours")
  end

  test "sans heure cette année, la part est vide (pas « 0 % ») et sans valorisation" do
    get "/api/v1/account", headers: @auth
    r = json["timesheet_ratio"]
    assert_nil r["share"]
    assert_nil r["value_cents"]
    assert_equal 0, r["total_hours"]
  end
end
