require "application_system_test_case"

# #1062 (ISC-960/961/962) — LA MISE EN AVANT, AU NAVIGATEUR.
#
# Trois choses qu'aucun test d'intégration ne peut dire : le geste ne NAVIGUE
# pas, le libellé bascule SUR PLACE, et l'animation respecte `prefers-reduced-
# motion`. Les deux premières se mesurent par un marqueur posé sur `window`
# avant le clic — un rechargement de page l'effacerait ; la troisième par un
# `MutationObserver` qui note si le calque d'animation est apparu, ce qui est la
# seule façon honnête de prouver une ABSENCE d'animation (une capture après coup
# ne verrait rien dans les deux cas).
#
# Le banc lance Chrome avec `--force-prefers-reduced-motion` : c'est donc le
# mode réduit qui est le cas NATUREL ici, et le cas « animation permise » est
# obtenu en remplaçant `matchMedia` dans la page.
class SpotlightsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub

    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)

    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                  recordable: Message.new, title: "Point météo de mars")
  end

  # Le marqueur qui meurt avec une navigation : posé sur `window`, il ne survit
  # ni à un `redirect`, ni à un rechargement Turbo Drive.
  def poser_le_temoin!
    page.execute_script("window.__tnStay = 'vivant'")
  end

  def temoin_vivant? = page.evaluate_script("window.__tnStay === 'vivant'")

  # Note toute apparition du calque d'animation, quelle que soit sa durée de vie
  # (il se retire tout seul — une lecture après coup le manquerait toujours).
  def guetter_le_calque!
    page.execute_script(<<~JS)
      window.__tnFlight = false
      new MutationObserver((lots) => {
        for (const lot of lots) {
          for (const n of lot.addedNodes) {
            if (n.nodeType !== 1) continue
            if (n.classList?.contains("tn-spotlight-flight") || n.querySelector?.(".tn-spotlight-flight")) {
              window.__tnFlight = true
            }
          }
        }
      }).observe(document.body, { childList: true, subtree: true })
    JS
  end

  def calque_vu? = page.evaluate_script("window.__tnFlight === true")

  def ouvrir_le_menu_de_la_barre!
    js_click '[data-testid="perma-toolbar"] [data-testid="overflow-trigger"]'
    assert_selector '[data-testid="perma-toolbar"] [data-testid="overflow-panel"]', wait: ATTENTE_SERVEUR
  end

  test "mettre en avant depuis la page d'un élément : le libellé bascule, la page ne navigue pas" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "h1", text: "Point météo de mars", wait: ATTENTE_SERVEUR

    poser_le_temoin!
    ouvrir_le_menu_de_la_barre!
    assert_selector '[data-testid="spine-spotlight"]', wait: ATTENTE_SERVEUR

    # Le ··· est justement un déclencheur de clic perdu : `js_click` vérifie
    # d'abord que le bouton est réellement atteignable, puis clique.
    js_click '[data-testid="spine-spotlight"]'

    # L'oracle est le LIBELLÉ, pas la base : c'est lui qui dit que la réponse
    # Turbo a été appliquée sur place.
    assert_selector '[data-testid="spine-unspotlight"]', wait: ATTENTE_SERVEUR
    assert_no_selector '[data-testid="spine-spotlight"]'
    assert temoin_vivant?, "la page a NAVIGUÉ : le témoin posé avant le clic a disparu"

    attendre_en_base!("la mise en avant n'a pas atterri") { @message.reload.spotlighted? }

    # …et l'élément est bien sur la page du projet ensuite, avec un lien vers LUI.
    visit project_path(@project, ancienne: 1)
    assert_selector '[data-testid="project-spotlights"]', wait: ATTENTE_SERVEUR
    lien = find('[data-testid="spotlight-row"] [data-testid="spotlight-link"]')
    assert_equal "Point météo de mars", lien.text.split("·").first.strip
    assert_equal message_path(@message), URI.parse(lien[:href]).path,
                 "le raccourci mène à l'élément, pas au projet"
  end

  test "retirer depuis la page du projet fait disparaître la ligne sans recharger" do
    @message.spotlight!(by: @user)
    sign_in_as @user
    visit project_path(@project, ancienne: 1)
    assert_selector '[data-testid="spotlight-row"]', wait: ATTENTE_SERVEUR

    poser_le_temoin!
    js_click '[data-testid="spotlight-row-remove"]'

    # Plus de ligne, plus de section : « aucune section quand rien n'est mis en
    # avant » vaut aussi APRÈS le retrait, pas seulement au chargement.
    assert_no_selector '[data-testid="spotlight-row"]', wait: ATTENTE_SERVEUR
    assert_no_selector '[data-testid="project-spotlights"]'
    assert temoin_vivant?, "la page a NAVIGUÉ au lieu de retirer la ligne en place"
    attendre_en_base!("le retrait n'a pas atterri") { !@message.reload.spotlighted? }
  end

  test "sous prefers-reduced-motion, aucune animation ne joue — et le geste reste complet" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "h1", text: "Point météo de mars", wait: ATTENTE_SERVEUR
    assert page.evaluate_script('window.matchMedia("(prefers-reduced-motion: reduce)").matches'),
           "prémisse du banc : Chrome est lancé avec --force-prefers-reduced-motion"

    guetter_le_calque!
    ouvrir_le_menu_de_la_barre!
    js_click '[data-testid="spine-spotlight"]'

    assert_selector '[data-testid="spine-unspotlight"]', wait: ATTENTE_SERVEUR
    assert_not calque_vu?, "le calque d'animation ne doit JAMAIS apparaître en mouvement réduit"
    assert @message.reload.spotlighted?, "le geste, lui, est allé jusqu'au bout"
  end

  # ── Les captures jointes à la PR ────────────────────────────────────────────
  #
  # Produites par le banc lui-même, et pas à la main : ce sont les MÊMES pages
  # que celles que les assertions viennent de lire, au même moment, avec les
  # mêmes données. Une capture prise dans un autre contexte ne prouverait rien
  # de ce qui est testé ici.
  test "captures — le menu, la section peuplée, et la page sans rien mis en avant" do
    todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Semis de printemps")
    todo = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                              recordable: Todo.new, title: "Commander les tuteurs de châtaignier")
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    evenement = Recording.compose!(bucket: @project, creator: @user, parent: agenda,
                                   recordable: ScheduleEntry.new(starts_at: 5.days.from_now.change(hour: 9)),
                                   title: "Chantier taille douce")

    sign_in_as @user

    # 1. La page du projet AVANT : aucune section, pas un mot gris.
    visit project_path(@project, ancienne: 1)
    assert_selector "h1", text: "Verger conservatoire", wait: ATTENTE_SERVEUR
    assert_no_selector '[data-testid="project-spotlights"]'
    page.save_screenshot(Rails.root.join("tmp/captures/1062-projet-sans-mis-en-avant.png").to_s)

    # 2. Le ··· d'un élément, ouvert sur l'entrée.
    visit message_path(@message)
    assert_selector "h1", text: "Point météo de mars", wait: ATTENTE_SERVEUR
    ouvrir_le_menu_de_la_barre!
    assert_selector '[data-testid="spine-spotlight"]', wait: ATTENTE_SERVEUR
    page.save_screenshot(Rails.root.join("tmp/captures/1062-menu-mettre-en-avant.png").to_s)

    # 3. La page du projet APRÈS, avec trois types différents.
    [ @message, todo, evenement ].each_with_index do |recording, i|
      recording.update!(spotlighted_at: (3 - i).hours.ago, spotlighted_by: @user)
    end
    visit project_path(@project, ancienne: 1)
    assert_selector '[data-testid="project-spotlights"]', wait: ATTENTE_SERVEUR
    assert_selector '[data-testid="spotlight-row"]', count: 3
    page.save_screenshot(Rails.root.join("tmp/captures/1062-projet-mis-en-avant.png").to_s)

    # 4. La même, en 390 px — la section doit tenir sans débordement latéral.
    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      visit project_path(@project, ancienne: 1)
      assert_selector '[data-testid="spotlight-row"]', count: 3, wait: ATTENTE_SERVEUR
      assert_equal 0, page.evaluate_script("window.scrollX"), "la page ne défile pas latéralement"
      page.save_screenshot(Rails.root.join("tmp/captures/1062-projet-mis-en-avant-mobile390.png").to_s)
    end
  end

  test "mouvement autorisé : le calque part vers le fil d'Ariane, puis se retire seul" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "h1", text: "Point météo de mars", wait: ATTENTE_SERVEUR

    # Chrome est lancé en mouvement réduit pour tout le banc : on rend ici la
    # réponse de `matchMedia` telle qu'elle serait sur la machine de quelqu'un
    # qui n'a rien demandé. C'est la LOGIQUE du contrôleur qu'on mesure.
    page.execute_script(<<~JS)
      const vrai = window.matchMedia.bind(window)
      window.matchMedia = (q) => (q.includes("reduced-motion") ? { matches: false, addEventListener() {}, removeEventListener() {} } : vrai(q))
    JS

    guetter_le_calque!
    ouvrir_le_menu_de_la_barre!
    js_click '[data-testid="spine-spotlight"]'

    assert_selector '[data-testid="spine-unspotlight"]', wait: ATTENTE_SERVEUR
    attendre_en_base!("le calque d'animation n'est jamais apparu") { calque_vu? }

    # Rien ne traîne : le calque se retire de lui-même une fois le vol terminé.
    attendre_en_base!("le calque d'animation est resté dans le DOM") do
      page.evaluate_script('document.querySelectorAll(".tn-spotlight-flight").length === 0')
    end
  end
end
