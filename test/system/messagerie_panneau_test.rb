require "application_system_test_case"

# La Messagerie EN PANNEAU (Michael, 2026-10-07) : « que ça s'affiche comme un
# panel (quasi pleine page) par-dessus la page actuelle, et qu'on puisse
# retourner à la page actuelle en recliquant l'icône dans My Bar ».
#
# Ce que seul le navigateur prouve : que l'icône ouvre le panneau SANS quitter
# la page, que le cadre porte la Messagerie sans son propre chrome, qu'on y
# change de canal sans écrire dans l'historique de l'onglet, que la même icône
# rend la page, et qu'un lien sorti de la Messagerie s'ouvre dans la page.
class MessageriePanneauSystemTest < ApplicationSystemTestCase
  CADRE = "[data-testid=messagerie-panneau-cadre]".freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")

    @ami = User.create!(email_address: "ami-panneau@terranova.test",
                        password: "password-ami-1234", full_name: "Ami Panneau")
    Membership.create!(user: @ami, hub: @hub, role: "member")
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @ami ])

    @projet = Project.create!(hub: @hub, name: "Verger Panneau", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
  end

  def panneau_ouvert?
    page.evaluate_script("!document.getElementById('messagerie-panneau').hidden")
  end

  def longueur_historique
    page.evaluate_script("window.history.length")
  end

  test "l'icône ouvre la Messagerie par-dessus la page, et la referme" do
    sign_in_as @user
    visit project_path(@projet)
    page_du_dessous = current_path

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    assert panneau_ouvert?
    assert_equal page_du_dessous, current_path, "la page du dessous n'a pas bougé"
    assert_equal "true", find("[data-testid=my-bar-pings]")["aria-expanded"]

    within_frame(find(CADRE)) do
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
      # Sans chrome : ni My Bar ni en-tête dans le cadre, c'est ceux de la page.
      assert_no_selector ".tn-my-bar", visible: :all
      assert_no_selector "header", visible: :all
      assert_selector "[data-testid=messagerie-canal]", text: "Verger Panneau"
    end

    # Le panneau couvre presque toute la page, et s'arrête au-dessus de la My
    # Bar : l'icône reste cliquable pour le refermer.
    geometrie = page.evaluate_script(<<~JS)
      (() => {
        const cadre = document.querySelector(".tn-panneau-messagerie-cadre").getBoundingClientRect()
        const barre = document.querySelector(".tn-my-bar").getBoundingClientRect()
        const icone = document.getElementById("my_bar_pings").getBoundingClientRect()
        const dessus = document.elementFromPoint(icone.left + icone.width / 2, icone.top + icone.height / 2)
        return { couverture: (cadre.width * cadre.height) / (window.innerWidth * window.innerHeight),
                 ecart: barre.top - cadre.bottom,
                 icone_visible: !!dessus.closest("#my_bar_pings") }
      })()
    JS
    assert_operator geometrie["couverture"], :>, 0.75, "le panneau doit être quasi pleine page"
    assert_operator geometrie["ecart"], :>=, 0, "le panneau ne recouvre pas la My Bar"
    assert geometrie["icone_visible"], "l'icône Pings reste cliquable panneau ouvert"

    screenshot_responsive("messagerie-panneau-ouvert")

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: :hidden
    assert_not panneau_ouvert?
    assert_equal page_du_dessous, current_path
  end

  test "changer de canal dans le panneau n'écrit pas dans l'historique de l'onglet" do
    sign_in_as @user
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    within_frame(find(CADRE)) { assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR }
    avant = longueur_historique

    within_frame(find(CADRE)) do
      find("[data-testid=messagerie-canal]", text: "Verger Panneau").click
      assert_selector "[data-testid=messagerie-panneau] [data-testid=chat-room]", wait: ATTENTE_SERVEUR
      assert_no_selector ".tn-my-bar", visible: :all
      find("[data-testid=messagerie-direct]", text: "Ami").click
      assert_selector "[data-testid=messagerie-panneau] [data-testid=ping-room]", wait: ATTENTE_SERVEUR
      assert_no_selector ".tn-my-bar", visible: :all
    end

    assert_equal avant, longueur_historique, "« Précédent » ne doit pas naviguer dans le panneau"
    assert_equal root_path, current_path
  end

  test "Échap et le voile rendent la page" do
    sign_in_as @user
    visit root_path

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    find("body").send_keys(:escape)
    assert_selector CADRE, visible: :hidden

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true
    page.execute_script("document.querySelector('.tn-panneau-messagerie-voile').click()")
    assert_selector CADRE, visible: :hidden
  end

  test "un lien qui sort de la Messagerie s'ouvre dans la page et referme le panneau" do
    sign_in_as @user
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR

    within_frame(find(CADRE)) do
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
      page.execute_script("window.Turbo.visit(#{project_path(@projet).to_json})")
    end

    assert_current_path project_path(@projet), wait: ATTENTE_SERVEUR
    assert_selector CADRE, visible: :hidden
  end

  # Panneau refermé, le cadre reste vivant et reçoit les messages en direct.
  # Personne ne les lit : ils ne doivent pas se marquer lus, sinon la boule
  # rouge de la My Bar ne s'allumerait jamais. À la réouverture, ils le sont.
  test "panneau refermé, un message qui arrive reste non lu ; rouvrir le lit" do
    @salon.subscriptions.find_or_create_by!(user: @user)
    sign_in_as @user
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    within_frame(find(CADRE)) do
      find("[data-testid=messagerie-canal]", text: "Verger Panneau").click
      assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR
    end
    marqueur = -> { CampfireRead.where(user: @user, campfire_id: @salon.recordable_id).pick(:read_at) }
    avant = marqueur.call
    assert_not_nil avant, "prémisse : ouvrir le salon l'a marqué lu"

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: :hidden
    @salon.recordable.lines.create!(creator: @ami, body: "Pendant que le panneau est fermé")
    within_frame(find(CADRE, visible: :all)) do
      assert_selector "#campfire_lines", text: "Pendant que le panneau est fermé", visible: :all, wait: ATTENTE_SERVEUR
    end
    sleep 3
    assert_equal avant, marqueur.call, "un panneau fermé ne lit rien"

    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true
    attendre_que(-> { marqueur.call.present? && marqueur.call > avant }, "la réouverture marque lu")
  end

  def attendre_que(condition, message)
    limite = Time.current + ATTENTE_SERVEUR
    until condition.call
      flunk message if Time.current > limite
      sleep 0.2
    end
  end

  # Un chargement COMPLET du cadre sans le repère (Turbo recharge la page
  # quand les feuilles changent après un déploiement) se rattrape seul.
  test "un rechargement complet du cadre revient sans chrome" do
    sign_in_as @user
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    within_frame(find(CADRE)) do
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
      page.execute_script("window.location.href = #{messagerie_path(liste: 1).to_json}")
      attendre_que(-> { page.evaluate_script("location.search").include?("panneau=1") }, "le cadre s'est rechargé avec le repère")
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
      assert_no_selector ".tn-my-bar", visible: :all
    end
  end

  # SUR LE CÔTÉ (Michael, 2026-10-27) : « discuter avec une personne de
  # quelque chose qu'on est en train de regarder sur l'écran ». La Messagerie
  # flotte en colonne à droite, la page reste visible et cliquable.
  def geometrie_du_panneau
    page.evaluate_script(<<~JS)
      (() => {
        const cadre = document.querySelector(".tn-panneau-messagerie-cadre").getBoundingClientRect()
        const voile = document.querySelector(".tn-panneau-messagerie-voile")
        const aGauche = document.elementFromPoint(window.innerWidth * 0.2, window.innerHeight * 0.5)
        return { couverture: (cadre.width * cadre.height) / (window.innerWidth * window.innerHeight),
                 largeur: cadre.width, marge_droite: window.innerWidth - cadre.right,
                 voile: getComputedStyle(voile).display,
                 page_a_gauche: !aGauche.closest("#messagerie-panneau") }
      })()
    JS
  end

  def oublier_le_mode
    page.execute_script("try { localStorage.clear(); sessionStorage.clear() } catch (e) {}")
  end

  test "sur le côté, la page reste visible et cliquable ; le choix est retenu" do
    sign_in_as @user
    visit project_path(@projet)
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=messagerie-panneau-agrandir]", visible: :hidden

    find("[data-testid=messagerie-panneau-sur-le-cote]").click
    assert_selector "[data-testid=messagerie-panneau-agrandir]", visible: true
    assert_selector "[data-testid=messagerie-panneau-sur-le-cote]", visible: :hidden
    g = geometrie_du_panneau
    assert_operator g["largeur"], :<=, 460, "une colonne, pas la page"
    assert_operator g["marge_droite"], :<, 40, "collée au bord droit"
    assert_equal "none", g["voile"], "pas de voile : la page reste lisible"
    assert g["page_a_gauche"], "la page reste cliquable à gauche"

    within_frame(find(CADRE)) do
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
    end
    screenshot_responsive("messagerie-panneau-sur-le-cote")

    # Échap appartient à la page : le panneau ne se referme pas.
    find("body").send_keys(:escape)
    assert panneau_ouvert?

    # Le choix survit à un rechargement complet.
    find("[data-testid=messagerie-panneau-fermer]").click
    assert_not panneau_ouvert?
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    assert_operator geometrie_du_panneau["largeur"], :<=, 460

    find("[data-testid=messagerie-panneau-agrandir]").click
    assert_operator geometrie_du_panneau["couverture"], :>, 0.75, "de retour en grand"
  ensure
    oublier_le_mode
  end

  test "sur le côté, le panneau suit la page qu'on visite, au même canal" do
    sign_in_as @user
    visit root_path
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    find("[data-testid=messagerie-panneau-sur-le-cote]").click
    within_frame(find(CADRE)) do
      find("[data-testid=messagerie-canal]", text: "Verger Panneau", wait: ATTENTE_SERVEUR).click
      assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR
    end

    page.execute_script("Turbo.visit(#{project_path(@projet).to_json})")
    assert_current_path project_path(@projet), wait: ATTENTE_SERVEUR
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
    assert panneau_ouvert?
    within_frame(find(CADRE)) do
      assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=messagerie-entete]", text: @salon.title
      assert_no_selector ".tn-my-bar", visible: :all
    end

    # Un lien sorti de la Messagerie s'ouvre dans la page, panneau gardé.
    within_frame(find(CADRE)) { page.execute_script("window.Turbo.visit(#{root_path.to_json})") }
    assert_current_path root_path, wait: ATTENTE_SERVEUR
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR
  ensure
    oublier_le_mode
  end

  test "l'adresse /messaging reste une page entière" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=messagerie-panneau] [data-testid=chat-room]", wait: ATTENTE_SERVEUR
    assert_selector ".tn-my-bar"

    # Sur la pleine page, l'icône reste un lien : pas de panneau en doublon.
    js_click "[data-testid=my-bar-pings]"
    assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
    assert_not panneau_ouvert?
  end

  # Michael, 2026-11-17 : la colonne garde sa position quand on ouvre un
  # message privé tout en bas, dans le panneau aussi.
  test "dans le panneau, ouvrir un message privé en bas garde la colonne en bas" do
    20.times do |i|
      projet = Project.create!(hub: @hub, name: format("Zone %02d", i), kind: "circle", creator: @user)
      projet.project_memberships.find_or_create_by!(user: @user)
      projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    end
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(1400, 700)
    visit project_path(@projet)
    js_click "[data-testid=my-bar-pings]"
    assert_selector CADRE, visible: true, wait: ATTENTE_SERVEUR

    within_frame(find(CADRE)) do
      assert_selector "[data-testid=messagerie-direct]", text: "Ami", wait: ATTENTE_SERVEUR
      avant = page.evaluate_script(<<~JS)
        (() => {
          const colonne = document.querySelector("[data-testid=messagerie-sommaire]")
          colonne.scrollTop = colonne.scrollHeight
          return colonne.scrollTop
        })()
      JS
      assert_operator avant, :>, 200, "la colonne doit défiler pour que le test ait un sens"

      page.execute_script(<<~JS)
        [ ...document.querySelectorAll("[data-testid=messagerie-direct]") ].find((a) => a.textContent.includes("Ami")).click()
      JS
      assert_selector "[data-testid=messagerie-direct][aria-current=page]", text: "Ami", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=messagerie-squelette]", wait: ATTENTE_SERVEUR
      apres = page.evaluate_script("document.querySelector('[data-testid=messagerie-sommaire]').scrollTop")
      assert_in_delta avant, apres, 2, "la colonne du panneau est restée en bas"
    end
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/messagerie-panneau-colonne-gardee-desktop.png").to_s)
  end
end
