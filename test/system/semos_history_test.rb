require "application_system_test_case"

# Semos, phase 8 (epic #826, ISC-1608) — l'historique reconnu dans un vrai
# navigateur : la carte de « Mes Semos » (heures d'avant, progression, prochain
# crédit) et le bloc du tableau de bord Finances. Captures desktop + mobile.
class SemosHistorySystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  include FinancioTestHelper

  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 8, 3)))
    SemosAccount.ensure_for!(@hub)
    @member = @admin.member
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: @admin, time_tracking_enabled: true)
    [ [ 96, Date.new(2024, 4, 13) ], [ 120, Date.new(2025, 3, 22) ], [ 84, Date.new(2026, 6, 6) ] ].each do |hours, day|
      Recording.compose!(bucket: project, creator: @admin, parent: nil, title: "temps",
                         recordable: Timesheet.new(user: @admin, hours: hours, billable: false, worked_on: day))
    end
    travel_to(Time.zone.local(2026, 8, 20, 12, 0)) { Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION) }
    [ Date.new(2026, 9, 1), Date.new(2026, 10, 1) ].each do |day|
      travel_to(day.in_time_zone.change(hour: 3, min: 20)) { Semos::History.run! }
    end
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "« Mes Semos » montre l'historique reconnu, sa progression et le prochain crédit" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    # La carte lit « le prochain crédit » par rapport à AUJOURD'HUI : passé le
    # 1er novembre sans nouvelle passe, il devient « cette nuit ». On rend donc
    # la page au milieu d'octobre, entre la passe du 1er octobre et la suivante.
    # La connexion, elle, se fait à l'heure réelle : le cookie de session porte
    # une date d'expiration que Chrome juge avec SA propre horloge.
    travel_to(Time.zone.local(2026, 10, 16, 9, 0)) do
      visit my_semisto_semos_path
      assert_selector "[data-testid=semos-recognized-history]", text: "Tu as donné 300 h avant le 2 août 2026"
      assert_selector "[data-testid=semos-recognized-progress]", text: "5 Semos reçus sur 300"
      assert_selector "[data-testid=semos-recognized-next]", text: "Prochain crédit le 1er novembre : +2,5 Semos."
      assert_selector "[data-testid=semos-line]", text: "Mois 2 sur 120"
      freeze_animations
      screenshot_responsive "my-semisto-semos-historique"
    end
  end

  test "Finances › Semos montre l'historique en totaux" do
    financio_grant!(@admin, @hub)
    sign_in_as @admin
    visit financio_semos_path
    assert_selector "[data-testid=finances-semos-history]", text: "300 h", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-semos-history]", text: "5 Semos"
    freeze_animations
    screenshot_fullpage "financio-semos-historique"
  end
end
