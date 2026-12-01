require "application_system_test_case"

# Ouvrir un canal (Michael, 2026-10-28 : « il faut parfois 1 seconde pour que
# la page s'ouvre et pendant ce temps, rien ne se passe visuellement »). Au
# navigateur : le clic surligne le canal et pose le squelette DANS LE MÊME
# tour de boucle, avant toute réponse du serveur ; et le menu ··· d'une ligne,
# qui n'est plus dans la page, arrive à son ouverture et fonctionne.
class MessagerieOuvertureRapideSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @salons = [ "Verger Dupont", "Jardin Martin" ].map do |nom|
      projet = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user)
      projet.project_memberships.find_or_create_by!(user: @user)
      (projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)).root_recording
    end
    @ligne = @salons.first.recordable.lines.create!(creator: @user, body: "On plante les poiriers quand ?")
    sign_in_as @user
  end

  test "le clic surligne le canal et montre un squelette avant que la page n'arrive" do
    visit messagerie_salon_path(@salons.first)
    assert_selector "[data-testid=campfire-line]", text: "poiriers"

    etat = page.evaluate_script(<<~JS)
      (() => {
        const lien = [ ...document.querySelectorAll("[data-testid=messagerie-canal]") ].find((a) => a.textContent.includes("Jardin Martin"))
        lien.click()
        return {
          courant: lien.getAttribute("aria-current"),
          surligne: lien.classList.contains("bg-info-bg"),
          ancien: document.querySelectorAll("[data-testid=messagerie-canal][aria-current=page]").length,
          squelette: !!document.querySelector("[data-testid=messagerie-panneau] [data-testid=messagerie-squelette]")
        }
      })()
    JS
    assert_equal({ "courant" => "page", "surligne" => true, "ancien" => 1, "squelette" => true }, etat)
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/messagerie-squelette-desktop.png").to_s)

    assert_current_path messagerie_salon_path(@salons.last)
    assert_no_selector "[data-testid=messagerie-squelette]"
    assert_selector "[data-testid=messagerie-canal][aria-current=page]", text: "Jardin Martin", count: 1
  end

  test "le menu ··· arrive à son ouverture, et réagir marche" do
    visit messagerie_salon_path(@salons.first)
    ligne = "#campfire_line_#{@ligne.id}"
    assert_no_selector "#{ligne} [data-testid=chat-boost-menu-emoji]", visible: :all

    page.execute_script("document.querySelector(`#{ligne} [data-testid=campfire-line-menu]`).open = true")
    assert_selector "#{ligne} [data-testid=chat-boost-menu-emoji]", count: Boost::QUICK_MENU.size
    page.save_screenshot(Rails.root.join("tmp/screenshots/messagerie-menu-a-la-demande-desktop.png").to_s)

    # Le clic natif de Capybara sur un panneau recalé en `position: fixed` se
    # perd en headless (même sur `campfires#show`, où le menu est dans la
    # page) : on clique le bouton lui-même.
    page.execute_script("document.querySelector(`#{ligne} [data-testid=chat-boost-menu-emoji]`).click()")
    assert_selector "#{ligne} [data-testid=chat-boost-chip]"
    assert_current_path messagerie_salon_path(@salons.first)
  end

  # Michael, 2026-11-17 : « si je clique sur un message privé tout en bas de la
  # sidebar, je veux rester là au moment où ça charge sur le côté ». La visite
  # remplace toute la page, colonne comprise : la nouvelle colonne reprend la
  # position de l'ancienne.
  test "ouvrir un canal en bas de la colonne garde la colonne là où elle était" do
    25.times do |i|
      projet = Project.create!(hub: @hub, name: format("Zone %02d", i), kind: "circle", creator: @user)
      projet.project_memberships.find_or_create_by!(user: @user)
      projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    end
    ami = User.create!(email_address: "ami-colonne@terranova.test", password: "password-ami-1234", full_name: "Zoé Colonne")
    Membership.create!(user: ami, hub: @hub, role: "member")
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, ami ])

    page.driver.browser.manage.window.resize_to(1400, 700)
    visit messagerie_salon_path(@salons.first)
    assert_selector "[data-testid=messagerie-direct]", text: "Zoé"

    avant = page.evaluate_script(<<~JS)
      (() => {
        const colonne = document.querySelector("[data-testid=messagerie-sommaire]")
        colonne.scrollTop = colonne.scrollHeight
        return colonne.scrollTop
      })()
    JS
    assert_operator avant, :>, 200, "la colonne doit défiler pour que le test ait un sens"

    page.execute_script(<<~JS)
      [ ...document.querySelectorAll("[data-testid=messagerie-direct]") ].find((a) => a.textContent.includes("Zoé")).click()
    JS
    assert_current_path messagerie_ping_path(conversation)
    assert_selector "[data-testid=messagerie-direct][aria-current=page]", text: "Zoé"
    apres = page.evaluate_script("document.querySelector('[data-testid=messagerie-sommaire]').scrollTop")
    assert_in_delta avant, apres, 2, "la colonne est restée en bas"
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/messagerie-colonne-gardee-desktop.png").to_s)

    # Revenir d'ailleurs dans la Messagerie repart d'en haut, comme avant.
    visit project_path(@salons.first.bucket)
    visit messagerie_salon_path(@salons.first)
    assert_selector "[data-testid=messagerie-sommaire]"
    assert_equal 0, page.evaluate_script("document.querySelector('[data-testid=messagerie-sommaire]').scrollTop")
  end
end
