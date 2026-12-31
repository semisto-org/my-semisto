require "test_helper"

# Semos, phase 8 (epic #826, D28, D35, ISC-1608) — l'historique reconnu à
# l'écran : « Mes Semos » montre au membre ses heures d'avant l'ouverture, ce
# qu'il en a reçu et son prochain crédit ; le guide le décrit comme en service
# et le dit au membre dans « Pour toi ».
class SemosHistoryScreensTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 16)))
    SemosAccount.ensure_for!(@hub)
    @member = members(:one_member)
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    [ 200, 112 ].each do |hours|
      Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                         recordable: Timesheet.new(user: users(:one), hours: hours / 2.0, billable: false, worked_on: Date.new(2025, 5, 3)))
      Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                         recordable: Timesheet.new(user: users(:one), hours: hours / 2.0, billable: false, worked_on: Date.new(2024, 9, 8)))
    end
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) })

  def assert_body(text) = assert_match CGI.escapeHTML(text), response.body

  test "avant le premier mois, « Mes Semos » annonce l'historique et son premier crédit" do
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-recognized-history]"
    assert_body "Tu as donné 312 h avant le 15 octobre 2026. Elles valent 312 Semos, reconnus un peu chaque mois pendant 10 ans."
    assert_select "[data-testid=semos-recognized-progress]", text: "0 Semos reçus sur 312"
    assert_select "[data-testid=semos-recognized-next]", text: /Prochain crédit le 1er novembre\u00A0: \+2,6 Semos\./
  end

  test "après un crédit, la progression et la ligne du registre se lisent" do
    travel_to Time.zone.local(2026, 11, 1, 3, 20)
    Semos::History.run!
    travel_to Time.zone.local(2026, 11, 1, 12, 0)
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-recognized-progress]", text: "2,6 Semos reçus sur 312"
    assert_select "[data-testid=semos-recognized-history]", text: /mois 1 sur 120/
    assert_select "[data-testid=semos-recognized-next]", text: /Prochain crédit le 1er décembre\u00A0: \+2,6 Semos\./
    assert_select "[data-testid=semos-line]", text: /Mois 1 sur 120 · tes 312 h données jusqu'au 15 octobre 2026/
  end

  test "sans heure d'avant l'ouverture, pas de carte" do
    Timesheet.update_all(worked_on: Date.new(2026, 10, 17))
    sign_in_portal
    get "/my/semos"
    assert_response :success
    assert_select "[data-testid=semos-recognized-history]", 0
  end

  test "le guide décrit l'historique comme en service et dit au membre où il en est" do
    sign_in_portal
    get "/my/semos/guide/earn"
    assert_response :success
    assert_body "une heure « Semos » pointée jusqu'au 15 octobre 2026 vaut, elle aussi, 1 Semos"
    assert_select "[data-testid=semos-guide-personal]", text: /Tu as donné 312 h avant l'ouverture des Semos : 0 Semos reçus sur 312, environ 2,6 par mois\./
    assert_select "[data-testid=semos-guide-paragraph] .my-semos-soon", 0 # le contrôle nocturne est en service (ISC-1610)
  end
end
