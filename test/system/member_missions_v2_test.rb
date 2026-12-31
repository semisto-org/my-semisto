require "application_system_test_case"

# v2, les missions de l'Espace Membre dans un vrai navigateur : on ouvre une
# mission depuis la liste, on lève la main avec un mot (enregistré en base),
# on le retire ; et ni la liste ni la mission ne débordent à 1280, 390 ni
# 320 px, même avec un titre d'un seul tenant.
class MemberMissionsV2Test < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @me = users(:two)
    @member = @me.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, category: "nursery_school",
                               duration_kind: "role", hours_envelope: 4, location: "Jardins d'ici", first_step: true,
                               description: "<p>Accueillir les graines du hub.</p>")
    @mission.outcomes.create!(title: "Un inventaire par mois")
    Mission.create!(hub: @hub, title: "Vergerhaiesmaresetsentiersdudomainesansaucuneespacepourcouper", places: 1,
                    category: "experience", duration_kind: "one_off")
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait.
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  # La frappe headless se perd par moments (voir `js_fill`) ; un champ React
  # contrôlé ne lit pas une valeur posée par `value =` : on passe par le
  # setter natif, puis l'événement `input` que React écoute.
  def write_in_react(label, text)
    page.execute_script(<<~JS, find_field(label), text)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de la liste à la mission, lever la main avec un mot, puis la baisser" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit "/app/member/missions"
      assert_selector "h1", text: "Food Forest Heroes", wait: SERVER_WAIT
      # js_click partout : sous l'émulation mobile et une machine chargée, le
      # clic natif de Selenium se perdait parfois (aucun pointerdown reçu par
      # la page), comme au changement de hub.
      within("[data-testid=missions-open]") { js_click("a", text: "Tenir la grainothèque") }
      assert_selector "h1", text: "Tenir la grainothèque", wait: SERVER_WAIT
      assert_selector "[data-testid=mission-outcome]", text: "Un inventaire par mois"

      write_in_react("Ton petit mot (facultatif)", "Libre le samedi")
      assert_field "Ton petit mot (facultatif)", with: "Libre le samedi"
      js_click("button", text: "Ça m'intéresse")
      assert_selector "[data-testid=mission-interest-yours]", wait: SERVER_WAIT
      wait_for_database!("la main levée n'a pas été enregistrée") { @mission.interests.find_by(member: @member)&.note == "Libre le samedi" }
      assert_selector "[data-testid=mission-interest-item]", text: "Libre le samedi"
      screenshot_fullpage "mission-membre"

      # « Annuler » rend le focus au bouton qui a ouvert la confirmation.
      js_click("[data-testid=mission-interest-withdraw]")
      within("[data-testid=mission-interest-withdraw-confirm]") { js_click("button", text: "Annuler") }
      # `document.activeElement` plutôt que `:focus`, qui exige que la fenêtre
      # headless ait elle-même le focus.
      focus = -> { page.evaluate_script("document.activeElement && document.activeElement.dataset.testid") }
      limit = Time.now + SERVER_WAIT
      sleep 0.05 until focus.call == "mission-interest-withdraw" || Time.now > limit
      assert_equal "mission-interest-withdraw", focus.call, "« Annuler » n'a pas rendu le focus au bouton"

      js_click("[data-testid=mission-interest-withdraw]")
      within("[data-testid=mission-interest-withdraw-confirm]") { js_click("button", text: "Je retire mon intérêt") }
      assert_no_selector "[data-testid=mission-interest-yours]", wait: SERVER_WAIT
      wait_for_database!("l'intérêt n'a pas été retiré") { !@mission.interests.exists?(member: @member) }
    end
  end

  test "ni la liste ni une mission ne débordent, à 1280, 390 et 320 px" do
    sign_in_as @me
    switched_to_hub!
    check = lambda do |width|
      visit "/app/member/missions"
      assert_selector "[data-testid=mission-card]", minimum: 2, wait: SERVER_WAIT
      assert_not overflows?, "la liste des missions déborde à #{width} px"
      visit "/app/member/missions/#{@mission.id}"
      assert_selector "[data-testid=mission-interest]", wait: SERVER_WAIT
      assert_not overflows?, "la mission déborde à #{width} px"
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
