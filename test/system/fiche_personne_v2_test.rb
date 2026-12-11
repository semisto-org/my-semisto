require "application_system_test_case"

# v2, la fiche d'une personne dans un vrai navigateur : sur « Les personnes du
# projet », le nom ouvre la fiche (rôle, heure locale, absence) ; Échap la
# ferme et rend le focus au nom ; ouverte, elle ne fait déborder la page ni à
# 1280, ni à 390, ni à 320 px, y compris ouverte plus bas dans la liste,
# page défilée ; le nom est une cible de 44 px.
class FichePersonneV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    @autre = User.create!(email_address: "camille-fiche@exemple.org", password: "secret123!",
                          first_name: "Camille", last_name: "Fichier-Longuenom", timezone: "Brussels",
                          away_from: Date.current - 1, away_until: Date.current + 6, away_message: "En formation")
    Membership.find_or_create_by!(user: @autre, hub: @hub)
    Current.set(user: @moi, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
      [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    end
    # Une liste assez longue pour que la dernière personne demande de défiler.
    @dernier = nil
    8.times do |i|
      u = User.create!(email_address: "membre-fiche-#{i}@exemple.org", password: "secret123!",
                       first_name: "Zoé#{i}", last_name: "Durand-Lavallée-Fictive")
      Membership.find_or_create_by!(user: u, hub: @hub)
      @projet.project_memberships.find_or_create_by!(user: u)
      @dernier = u
    end
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")
  def focus_sur_le_nom? = page.evaluate_script("document.activeElement?.dataset?.testid === 'person-name' && document.activeElement.textContent.includes('Camille')")

  test "le nom ouvre la fiche ; Échap la ferme et rend le focus ; pas de débordement à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    [ 1280, 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 900) do
        visit "/app/projets/#{@projet.id}/personnes"
        nom = find("[data-testid=person-name]", text: "Camille", wait: ATTENTE_SERVEUR)
        nom.click
        within("[data-testid=person-card]", wait: ATTENTE_SERVEUR) do
          assert_text "Camille Fichier-Longuenom"
          assert_text "Membre"
          assert_text "heure locale"
          assert_selector "[data-testid=person-card-away]", text: "En formation"
          assert_button "Envoyer un message"
        end
        etat = page.evaluate_script("(() => { const r = document.querySelector('[data-testid=person-card]').getBoundingClientRect(); return [r.left, r.right, document.documentElement.scrollWidth, document.documentElement.clientWidth].join(' ') })()")
        assert_not deborde?, "la fiche ouverte fait déborder la page à #{largeur} px (#{etat})"
        bord = page.evaluate_script("document.querySelector('[data-testid=person-card]').getBoundingClientRect().right")
        assert_operator bord, :<=, largeur, "la fiche sort de l'écran à #{largeur} px"
        screenshot_fullpage "fiche-personne-#{largeur}"
        page.driver.browser.action.send_keys(:escape).perform # au titre de la fiche, qui a le focus
        assert_no_selector "[data-testid=person-card]", wait: ATTENTE_SERVEUR
        assert focus_sur_le_nom?, "le focus n'est pas revenu au nom"
      end
    end
  end

  test "à 320 px, page défilée, la fiche de la dernière personne ne fait pas déborder ; le nom fait 44 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    en_mobile(largeur: 320, hauteur: 640) do
      visit "/app/projets/#{@projet.id}/personnes"
      # La liste entière d'abord : un nom saisi pendant qu'elle se compose peut être remplacé sous le clic.
      assert_selector "[data-testid=person-name]", count: 10, wait: ATTENTE_SERVEUR
      hauteur = page.evaluate_script("document.querySelector('[data-testid=person-name]').getBoundingClientRect().height")
      assert_operator hauteur, :>=, 44, "le nom n'est pas une cible de 44 px (#{hauteur})"
      sur_le_noeud_vivant!("amener la dernière personne au milieu de l'écran") do
        page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", find("[data-testid=person-name]", text: "Zoé7"))
      end
      assert_operator page.evaluate_script("window.scrollY"), :>, 0, "la page n'a pas défilé"
      js_click("[data-testid=person-name]", text: "Zoé7")
      assert_selector "[data-testid=person-card]", text: @dernier.full_name, wait: ATTENTE_SERVEUR
      etat = page.evaluate_script("(() => { const r = document.querySelector('[data-testid=person-card]').getBoundingClientRect(); return [r.left, r.right, document.documentElement.scrollWidth, document.documentElement.clientWidth].join(' ') })()")
      assert_not deborde?, "la fiche ouverte fait déborder la page défilée à 320 px (#{etat})"
      screenshot_fullpage "fiche-personne-320-defilee"
    end
  end

  test "« Les tâches de » et « Ce que … a fait récemment » mènent aux écrans React, dans le hub de la fiche" do
    sign_in_as @moi
    bascule_sur_le_hub!
    visit "/app/projets/#{@projet.id}/personnes"
    find("[data-testid=person-name]", text: "Camille", wait: ATTENTE_SERVEUR).click
    within("[data-testid=person-card]", wait: ATTENTE_SERVEUR) do
      assert_selector "a[href='/app/people/#{@autre.id}/activity?hub=#{@hub.id}']", text: "a fait récemment"
      js_click("a", text: "Les tâches de")
    end
    assert_current_path "/app/people/#{@autre.id}/tasks?hub=#{@hub.id}", wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "Camille", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=taches-personne-vide], [data-testid=taches-personne-item]", wait: ATTENTE_SERVEUR
  end
end
