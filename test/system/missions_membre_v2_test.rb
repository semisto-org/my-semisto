require "application_system_test_case"

# v2, les missions de l'Espace Membre dans un vrai navigateur : on ouvre une
# mission depuis la liste, on lève la main avec un mot (enregistré en base),
# on le retire ; et ni la liste ni la mission ne débordent à 1280, 390 ni
# 320 px, même avec un titre d'un seul tenant.
class MissionsMembreV2Test < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:two)
    @membre = @moi.member
    unless @membre.asbl_member?
      MemberEnrollment.create!(member: @membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, category: "nursery_school",
                               duration_kind: "role", hours_envelope: 4, location: "Jardins d'ici", first_step: true,
                               description: "<p>Accueillir les graines du hub.</p>")
    @mission.outcomes.create!(title: "Un inventaire par mois")
    Mission.create!(hub: @hub, title: "Vergerhaiesmaresetsentiersdudomainesansaucuneespacepourcouper", places: 1,
                    category: "experience", duration_kind: "one_off")
  end

  def bascule_sur_le_hub!
    visit hubs_path
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait.
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de la liste à la mission, lever la main avec un mot, puis la baisser" do
    sign_in_as @moi
    bascule_sur_le_hub!
    en_mobile(largeur: 390, hauteur: 800) do
      visit "/app/member/missions"
      assert_selector "h1", text: "Food Forest Heroes", wait: ATTENTE_SERVEUR
      within("[data-testid=missions-open]") { find("a", text: "Tenir la grainothèque").click }
      assert_selector "h1", text: "Tenir la grainothèque", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=mission-outcome]", text: "Un inventaire par mois"

      fill_in "Ton petit mot (facultatif)", with: "Libre le samedi"
      click_button "Ça m'intéresse"
      assert_selector "[data-testid=mission-interest-yours]", wait: ATTENTE_SERVEUR
      attendre_en_base!("la main levée n'a pas été enregistrée") { @mission.interests.find_by(member: @membre)&.note == "Libre le samedi" }
      assert_selector "[data-testid=mission-interest-item]", text: "Libre le samedi"
      screenshot_fullpage "mission-membre"

      click_button "Je retire mon intérêt"
      within("[data-testid=mission-interest-withdraw-confirm]") { click_button "Je retire mon intérêt" }
      assert_no_selector "[data-testid=mission-interest-yours]", wait: ATTENTE_SERVEUR
      attendre_en_base!("l'intérêt n'a pas été retiré") { !@mission.interests.exists?(member: @membre) }
    end
  end

  test "ni la liste ni une mission ne débordent, à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    verifier = lambda do |largeur|
      visit "/app/member/missions"
      assert_selector "[data-testid=mission-card]", minimum: 2, wait: ATTENTE_SERVEUR
      assert_not deborde?, "la liste des missions déborde à #{largeur} px"
      visit "/app/member/missions/#{@mission.id}"
      assert_selector "[data-testid=mission-interest]", wait: ATTENTE_SERVEUR
      assert_not deborde?, "la mission déborde à #{largeur} px"
    end
    page.current_window.resize_to(1280, 900)
    verifier.call(1280)
    [ 390, 320 ].each { |l| en_mobile(largeur: l, hauteur: 700) { verifier.call(l) } }
  end
end
