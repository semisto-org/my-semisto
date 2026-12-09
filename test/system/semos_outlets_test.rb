require "application_system_test_case"

# Semos, phase 7 (epic #826, ISC-1607) — les débouchés dans un vrai navigateur :
# le membre achète un plant après avoir coché la confirmation et reçoit son bon ;
# l'admin pose le catalogue ratifié et remet le bon. Captures desktop + mobile.
class SemosOutletsSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    @member = Member.create!(email: "lou.debouches@example.com", name: "Lou Martin", locale: "fr")
    @member.member_enrollments.create!(hub: @hub)
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  def open_catalogue!
    SemosOutlet.seed_ratified!(@hub).each { _1.update!(active: true) }
    @hub.semos_outlets.find_by(title: "Journée de module").update!(title: "Journée de module · Taille des fruitiers, 22 novembre")
  end

  test "le membre achète des plants en Semos, confirme, et reçoit son bon" do
    open_catalogue!
    wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: wallet, amount_cents: 1_200, kind: "volunteer_grant")

    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    visit my_semisto_semos_path
    find("[data-testid=semos-spend-link]").click
    # 2026-11-03 (Michael) : on dépense dans la marketplace, « Proposé par Semisto ».
    assert_text I18n.t("marketplace.semisto.hint")
    assert_selector "[data-testid=marketplace-outlet]", count: 5
    freeze_animations
    screenshot_responsive "my-semisto-semos-depenser"

    find("#debouche-#{@hub.semos_outlets.find_by(title: "Godet ou jeune plant").id} a").click
    godet = find("[data-testid=semos-outlet]")
    within(godet) do
      find("[data-testid=semos-outlet-quantity]").set("3")
      # Sans la case, le navigateur bloque l'envoi : rien n'est dépensé.
      find("[data-testid=semos-outlet-buy]").click
    end
    assert_equal 0, SemosRedemption.count
    within(godet) do
      find("[data-testid=semos-outlet-confirm]").check
      find("[data-testid=semos-outlet-buy]").click
    end

    assert_selector "[data-testid=semos-redemption]", count: 1, wait: ATTENTE_SERVEUR
    bon = SemosRedemption.last
    assert_text "C'est fait. Ton bon #{bon.code}"
    assert_equal 3, bon.quantity
    assert_equal 1_700 - 300, wallet.balance_cents
    freeze_animations
    screenshot_responsive "my-semisto-semos-bon"

    visit my_semisto_semos_guide_chapter_path("spend")
    assert_selector "[data-testid=semos-guide-outlet]", count: 5
    freeze_animations
    screenshot_responsive "my-semisto-semos-guide-depenser"
  end

  test "l'admin pose le catalogue ratifié, l'ouvre et remet un bon" do
    sign_in_as @admin
    visit hub_settings_semos_outlets_path
    js_submit "[data-testid=semos-outlets-seed-button] button"
    assert_selector "[data-testid=semos-admin-outlet]", count: 5, wait: ATTENTE_SERVEUR

    outlet = @hub.semos_outlets.find_by(title: "Godet ou jeune plant")
    find("#debouche-#{outlet.id} summary").click
    within("#debouche-#{outlet.id}") do
      find("[data-testid=semos-outlet-active]").check
      js_submit "[data-testid=semos-outlet-submit]"
    end
    assert_text I18n.t("hub_settings.semos_outlets.updated"), wait: ATTENTE_SERVEUR
    assert outlet.reload.active?

    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    bon = Semos::Purchase.buy!(member: @member, outlet: outlet, quantity: 2)
    visit hub_settings_semos_outlets_path
    assert_selector "[data-testid=semos-pending-redemption]", text: bon.code
    freeze_animations
    screenshot_responsive "hub-settings-semos-debouches"

    js_submit "[data-testid=semos-honor] button"
    assert_text I18n.t("hub_settings.semos_outlets.honored", code: bon.code), wait: ATTENTE_SERVEUR
    assert bon.reload.honored?
  end
end
