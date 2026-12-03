require "application_system_test_case"

# v2 (C7) : les réglages simples et les intégrations du hub dans l'app React,
# dans un vrai navigateur. Une admin entre par la carte « Savoirs de Nova » du
# tableau de bord, écrit un savoir dans l'éditeur riche, le voit, le coupe ; et
# aucun des sept écrans ne déborde à 320 px ni à 1280 px.
class HubReglagesNovaTest < ApplicationSystemTestCase
  ECRANS = %w[langue finances fiscalite accueil google nova jetons].freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    NovaSkill.create!(hub: @hub, title: "Proposition au titre particulièrement long pour voir comment il se coupe sur un petit écran",
                      body: "<p>Un savoir proposé.</p>", pending: true, enabled: false)
    ApiToken.create!(user: @user, hub: @hub, name: "outil-au-nom-tres-long-sans-espace-pour-tester-la-coupure")
  end

  def bascule_sur_le_hub!
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "une admin écrit un savoir dans l'app, le voit et le coupe" do
    sign_in_as @user
    bascule_sur_le_hub!
    visit hub_settings_root_path
    js_click("[data-testid=hub-settings-nova-skills-link]")
    assert_selector "h1", text: "Nova", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=nova-proposition]"

    find("[data-testid=nova-ajouter-savoir]").click
    assert_selector "h2", text: "Nouveau savoir"
    fill_in "Titre", with: "Tarifs de la pépinière"
    fill_in "Quand l'utiliser (facultatif)", with: "quand on demande un prix"
    zone = find("#nova-corps")
    zone.click
    zone.send_keys("Un scion greffé : 12 €.")
    assert_selector "#nova-corps", text: "Un scion greffé"
    find("[data-testid=nova-enregistrer]").click

    assert_selector "[data-testid=reglages-annonce]", text: "Savoir « Tarifs de la pépinière » ajouté.", wait: ATTENTE_SERVEUR
    skill = NovaSkill.find_by!(hub: @hub, title: "Tarifs de la pépinière")
    assert_includes skill.corps, "Un scion greffé : 12 €."
    assert_equal "quand on demande un prix", skill.usage

    find("button[aria-label='Couper « Tarifs de la pépinière »']").click
    attendre_en_base!("le savoir n'a pas été coupé") { !skill.reload.enabled }
    assert_selector "button[aria-label='Activer « Tarifs de la pépinière »']", wait: ATTENTE_SERVEUR
  end

  test "aucun écran ne déborde, à 1280 comme à 320 px" do
    sign_in_as @user
    bascule_sur_le_hub!
    page.current_window.resize_to(1280, 900)
    ECRANS.each do |ecran|
      visit "/app/hub/reglages/#{ecran}"
      assert_selector "[data-testid=entree-#{ecran}][aria-current=page]", visible: :all, wait: ATTENTE_SERVEUR
      assert_not deborde?, "#{ecran} déborde à 1280 px"
    end
    en_mobile(largeur: 320, hauteur: 700) do
      ECRANS.each do |ecran|
        visit "/app/hub/reglages/#{ecran}"
        assert_selector "[data-testid=entree-#{ecran}][aria-current=page]", visible: :all, wait: ATTENTE_SERVEUR
        assert_not deborde?, "#{ecran} déborde à 320 px"
      end
    end
  end
end
