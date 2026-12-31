require "application_system_test_case"

# v2, « Mon adhésion » dans un vrai navigateur : depuis l'onglet de « Mon
# profil », la cotisation à régler et son lien, puis la demande « devenir
# membre effectif » avec un mot (enregistrée en base) ; et la page ne déborde
# ni à 1280, ni à 390, ni à 320 px, même avec un titre d'AG d'un seul tenant.
# Personnes fictives.
class MemberMembershipV2Test < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @me = users(:two)
    @member = @me.member
    MemberEnrollment.where(member: @member).destroy_all
    @membership = MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active",
                                         membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    fee = @membership.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                            amount_cents: 2000, source: "paid_online", status: "pending")
    @payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait.
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  # Un champ React contrôlé ne lit pas une valeur posée par `value =` : on
  # passe par le setter natif, puis l'événement `input` que React écoute.
  def write_in_react(field, text)
    page.execute_script(<<~JS, field, text)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de l'onglet à l'adhésion, le lien de paiement, puis devenir membre effectif" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit "/app/member/profile"
      assert_selector "[data-testid=profile-tabs]", wait: SERVER_WAIT
      # js_click partout : sous l'émulation mobile, le clic natif de Selenium
      # se perdait parfois (aucun pointerdown reçu par la page).
      within("[data-testid=profile-tabs]") { js_click("a", text: "Mon adhésion") }
      assert_selector "[data-testid=membership-card]", wait: SERVER_WAIT
      assert_selector "[data-testid=membership-type]", text: "Membre adhérent"
      assert_selector "a[data-testid=pay-fee][href$='/pay/#{@payment.pay_token}']"

      write_in_react(find_field("Ta motivation (facultatif)"), "Je veux voter.")
      js_click("[data-testid=effectif-request-submit]")
      assert_selector "[data-testid=effectif-pending]", wait: SERVER_WAIT
      wait_for_database!("la demande n'a pas été enregistrée") { @membership.full_member_requests.pending.first&.motivation == "Je veux voter." }
      assert_selector "[data-testid=effectif-annonce]", text: "Demande enregistrée"
      screenshot_fullpage "mon-adhesion"
    end
  end

  test "l'adhésion ne déborde pas, à 1280, 390 et 320 px" do
    @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "Assembléegénéraleextraordinairedelassociationsansaucuneespace")
    @membership.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    sign_in_as @me
    switched_to_hub!
    check = lambda do |width|
      visit "/app/member/membership"
      assert_selector "[data-testid=assembly-link]", wait: SERVER_WAIT
      assert_not overflows?, "l'adhésion déborde à #{width} px"
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
