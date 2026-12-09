require "application_system_test_case"

# Semos (epic #826, ISC-1609) — « Envoyer des Semos » dans un vrai navigateur :
# choisir une personne, un montant, un objet, confirmer, et retrouver l'envoi
# dans son relevé. Captures desktop + mobile de la page d'envoi et du relevé.
class SemosTransfersSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @member = @admin.member
    @lea = members(:two_member)
    @lea.update!(visible_in_directory: true, name: "Léa Dubois")
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    Semos::Wallet.activate!(@lea, accepted_version: SemosCharter::VERSION)
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "envoyer 2,5 Semos à une personne de l'annuaire, puis le retrouver dans son relevé" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    visit my_semisto_semos_path
    find("[data-testid=semos-transfer-link]").click

    assert_selector "[data-testid=semos-transfer-recipient]", text: @lea.name
    find("[data-testid=semos-transfer-recipient]", text: @lea.name).click
    find("[data-testid=semos-transfer-amount]").fill_in(with: "2,5")
    fill_in "memo", with: "Greffe de pommiers"
    freeze_animations
    screenshot_fullpage "my-semisto-semos-envoyer"

    find("[data-testid=semos-transfer-confirm]").click
    click_on I18n.t("my_semisto.semos_transfers.submit")

    assert_text "C'est envoyé : 2,5 Semos à #{@lea.name}."
    assert_selector "[data-testid=semos-line]", text: "à #{@lea.name} · Greffe de pommiers"
    freeze_animations
    screenshot_responsive "my-semisto-semos-apres-envoi"
  end
end
