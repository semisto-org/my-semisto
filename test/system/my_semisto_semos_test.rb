require "application_system_test_case"

# Semos phase 3 (epic #826, ISC-212, ISC-1601) — le parcours du membre dans un
# vrai navigateur : la charte, la case à cocher obligatoire, l'activation, puis
# le solde et l'historique. Captures desktop + mobile.
class MySemistoSemosSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "lou.semos@example.com", name: "Lou Martin", locale: "fr")
    @member.member_enrollments.create!(hub: @hub)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "activer son portefeuille en acceptant la charte, puis lire son solde" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    click_link I18n.t("my_semisto.nav.semos_open"), match: :first

    assert_text I18n.t("my_semisto.semos.activate_title")
    assert_selector "[data-testid=semos-charter] li", count: 12
    freeze_animations
    screenshot_responsive "my-semisto-semos-activation"

    # Sans cocher la case, le navigateur bloque l'envoi : rien ne s'ouvre.
    click_button I18n.t("my_semisto.semos.activate_button")
    assert_text I18n.t("my_semisto.semos.activate_title")
    assert_nil SemosAccount.wallet_of(@member)

    check I18n.t("my_semisto.semos.accept_checkbox", version: SemosCharter::VERSION)
    click_button I18n.t("my_semisto.semos.activate_button")

    assert_text I18n.t("my_semisto.semos.activated")
    within("[data-testid=semos-balance]") { assert_text "5 Semos" }
    assert_selector "[data-testid=semos-line]", count: 1
    freeze_animations
    screenshot_responsive "my-semisto-semos-portefeuille"
    assert_equal 500, SemosAccount.wallet_of(@member).balance_cents
  end

  test "les heures « Semos » du pointage : annoncées pour la nuit, puis créditées" do
    member = members(:one_member)
    user = users(:one)
    Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION)
    @hub.ensure_default_structure!
    project = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle", creator: user, time_tracking_enabled: true)
    [ [ 2, Date.yesterday - 1 ], [ 1.5, Date.yesterday ] ].each do |hours, day|
      Recording.compose!(bucket: project, creator: user, parent: nil, title: "temps",
                         recordable: Timesheet.new(user: user, hours: hours, billable: false, worked_on: day))
    end
    SemosEmissionJob.perform_now
    Recording.compose!(bucket: project, creator: user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: user, hours: 3, billable: false, worked_on: Date.current))

    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
    visit my_semisto_semos_path
    within("[data-testid=semos-balance]") do
      assert_text "8,5 Semos"
      assert_text I18n.t("my_semisto.semos.pending_tonight", amount: "3")
    end
    assert_selector "[data-testid=semos-line]", text: "Verger partagé", count: 2
    freeze_animations
    screenshot_responsive "my-semisto-semos-heures"
  end

  test "la part offerte d'un chantier de design : l'acompte crédité, le solde annoncé pour la nuit" do
    member = members(:one_member)
    Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION)
    @hub.ensure_default_structure!
    design = Project.create!(hub: @hub, name: "Jardin de Léa", kind: "design", creator: users(:one), access: "all_access")
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com", member: member)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    pay = ->(name, cents, on) {
      Revenue.create!(hub: @hub, structure: Structure.default_for(@hub), name: name, project: design, status: "received",
                      date: on, received_at: on, vat_rate: "21", amount_excl_vat_cents: cents)
    }
    pay.call("Acompte", 200_000, Date.yesterday)
    SemosInvoicesJob.perform_now
    pay.call("Solde", 400_000, Date.current)

    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
    visit my_semisto_semos_path
    within("[data-testid=semos-balance]") do
      assert_text "7,5 Semos"
      assert_text I18n.t("my_semisto.semos.pending_client_share", amount: "5")
    end
    assert_selector "[data-testid=semos-line]", text: "Jardin de Léa · ta facture de 2 000 € HT payée le"
    freeze_animations
    screenshot_responsive "my-semisto-semos-part-client"
  end
end
