require "application_system_test_case"

# v2, « Mon profil » et « Ma carte de membre » dans un vrai navigateur : on
# corrige sa fiche (enregistrée en base), on se rend visible dans l'annuaire
# d'un geste, on habille sa carte à son image ; et aucun des deux écrans ne
# déborde à 1280, 390 ni 320 px, même avec un nom d'un seul tenant.
# Personnes fictives.
class MemberProfileV2Test < ApplicationSystemTestCase
  class FakeGeocoder
    def get_json(_params) = []
  end

  setup do
    @hub = hubs(:wallonie)
    @me = users(:two)
    @member = @me.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @member.update!(visible_in_directory: false, card_plant: "pommier", card_fruit: "plum", card_phrase: nil, phone: "")
    CityGeocoder.transport = FakeGeocoder.new
  end

  teardown { CityGeocoder.transport = nil }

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

  test "corriger sa fiche, se rendre visible dans l'annuaire, puis habiller sa carte" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit "/app/member/profile"
      assert_selector "h1", text: "Mon Profil", wait: SERVER_WAIT

      # js_click partout : sous l'émulation mobile, le clic natif de Selenium
      # se perdait parfois (aucun pointerdown reçu par la page).
      write_in_react(find("[data-testid=profile-phone]"), "+32 470 00 00 01")
      js_click("[data-testid=profile-submit]")
      assert_selector "[data-testid=profile-annonce]", text: I18n.t("my_semisto.profile.saved"), wait: SERVER_WAIT
      wait_for_database!("la fiche n'a pas été enregistrée") { @member.reload.phone == "+32 470 00 00 01" }

      js_click("[data-testid=visibility-switch]")
      assert_selector "[data-testid=visibility-switch][aria-checked=true]", wait: SERVER_WAIT
      wait_for_database!("l'annuaire n'a pas basculé") { @member.reload.visible_in_directory? }
      screenshot_fullpage "mon-profil"

      within("[data-testid=profile-tabs]") { js_click("a", text: "Ma carte") }
      assert_selector "[data-testid=carte-recto]", wait: SERVER_WAIT
      assert_selector "[data-testid=carte-qr] svg", wait: SERVER_WAIT

      js_click("label.mc-plants__item[title='La forêt comestible']")
      js_click("label.mc-swatches__item[title='#{I18n.t('my_semisto.card.fruits.greengage')}']")
      write_in_react(find("[data-testid=carte-phrase-champ]"), "Je plante pour demain")
      assert_selector "[data-testid=carte-phrase]", text: "Je plante pour demain"
      js_click("[data-testid=carte-enregistrer]")
      assert_selector "[data-testid=carte-annonce]", text: I18n.t("my_semisto.card.saved"), wait: SERVER_WAIT
      wait_for_database!("la carte n'a pas été enregistrée") do
        @member.reload
        [ @member.card_plant, @member.card_fruit, @member.card_phrase ] == [ "foret", "greengage", "Je plante pour demain" ]
      end
      screenshot_fullpage "ma-carte"

      # « Me déconnecter », la seule déconnexion du côté membre : la session de
      # l'app se ferme et la connexion du portail s'ouvre.
      js_click("[data-testid=profile-logout]")
      assert_current_path "/session/new", wait: SERVER_WAIT
      wait_for_database!("la session de l'app n'est pas fermée") { @me.sessions.reload.none? }
    end
  end

  test "ni le profil ni la carte ne débordent, à 1280, 390 et 320 px" do
    @member.update!(name: "Camillevergerhaiesmaresetsentiersdudomaine Essaisansaucuneespacepourcouper")
    sign_in_as @me
    switched_to_hub!
    check = lambda do |width|
      visit "/app/member/profile"
      assert_selector "[data-testid=profile-form]", wait: SERVER_WAIT
      assert_not overflows?, "le profil déborde à #{width} px"
      visit "/app/member/card"
      assert_selector "[data-testid=carte-recto]", wait: SERVER_WAIT
      assert_not overflows?, "la carte déborde à #{width} px"
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
