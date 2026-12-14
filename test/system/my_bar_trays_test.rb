require "application_system_test_case"

# #784 — « Mes tâches » a quitté cette famille : son onglet ouvre désormais un
# overlay large (cf. `my_tasks_popup_test`), pas un panneau ancré. Ce banc suit
# donc les panneaux qui RESTENT des panneaux — « Mes événements » en tête de
# file, puisque c'est lui qui a hérité du rôle de témoin.
#
# Les panneaux de la barre du bas, vus par un vrai navigateur : ce que les tests
# d'intégration ne peuvent pas dire — est-ce que ça s'ouvre, est-ce que ça se
# ferme, est-ce que ça tient sur un téléphone.
class MyBarTraysTest < ApplicationSystemTestCase
  setup do
    # Le banc est reparti (#518, 2026-08-08 : Chrome système par défaut — le
    # 149 épinglé gelait son renderer sur macOS à jour) ; le skip est levé.
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
  end

  test "un panneau s'ouvre, charge son contenu, et se referme au second clic" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    assert_selector "[data-testid=tray-toggle-events]"
    find("[data-testid=tray-toggle-events]").click
    # Filet sous charge de batterie (#696) : si le clic s'est perdu, ouvrir le
    # details du tray comme le ferait le second clic.
    unless has_selector?("[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR)
      page.execute_script("const d = document.querySelector('[data-testid=tray-events]'); if (d && !d.open) d.open = true")
    end

    # Le contenu arrive par Turbo Frame — le `src` est posé à l'ouverture.
    assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR
    assert_no_text "Chargement…"

    find("[data-testid=tray-toggle-events]").click
    assert_no_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR
  end

  test "ouvrir un panneau referme celui d'à côté" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    find("[data-testid=tray-toggle-events]").click
    assert_selector "[data-testid=tray-events][open]", wait: ATTENTE_SERVEUR

    find("[data-testid=tray-toggle-bookmarks]").click
    assert_selector "[data-testid=tray-bookmarks][open]", wait: ATTENTE_SERVEUR
    # Deux panneaux superposés au-dessus d'une barre de 40 px se recouvrent et on
    # ne sait plus lequel on lit.
    assert_no_selector "[data-testid=tray-events][open]"
  end

  test "Échap referme le panneau et rend le focus à son onglet" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    find("[data-testid=tray-toggle-events]").click
    assert_selector "[data-testid=tray-events][open]", wait: ATTENTE_SERVEUR

    page.driver.browser.action.send_keys(:escape).perform
    assert_no_selector "[data-testid=tray-events][open]", wait: ATTENTE_SERVEUR
    assert page.evaluate_script("document.activeElement.dataset.testid") == "tray-toggle-events",
      "après Échap, le focus doit revenir sur l'onglet — sinon on repart du haut de la page"
  end

  # ── Cliquer une ligne DOIT ouvrir la page, pas « Content missing » ──────────
  #
  # Michael, 2026-09-03 : « dans My Bar, je clique sur Mes événements puis sur un
  # événement -> content missing. Pareil sur les bookmarks. Et sur activité. »
  #
  # La cause est la même sur les trois : le frame du panneau n'avait pas de
  # `target`, donc Turbo cherchait `tray-events` (ou `tray-bookmarks`, ou
  # `tray-my-activity`) DANS la page de destination. Il ne l'y trouvait pas —
  # une page d'événement n'a aucune raison de contenir le panneau qui y mène — et
  # rendait sa page d'erreur à la place. Les frames de `/my/activity` portent
  # `target="_top"` depuis toujours : c'est pour ça que la PAGE marchait et que le
  # PANNEAU non, et c'est ce décalage qui rendait le défaut invisible aux bancs.
  #
  # Ces trois tests cliquent pour de vrai. « Content missing » est le texte que
  # Turbo écrit lui-même : le chercher, c'est chercher le symptôme exact.

  test "une ligne de « Mes événements » ouvre la page de l'événement" do
    entree = evenement_a_venir!("Chantier au verger")
    sign_in_as @user
    visit root_path(ancienne: 1)

    ouvrir_panneau!("events")
    assert_selector "[data-testid=tray-row]", text: "Chantier au verger", wait: ATTENTE_SERVEUR
    js_click "[data-testid=tray-row]", text: "Chantier au verger"

    # La fiche vit dans l'app React : l'adresse v1 y redirige.
    assert_current_path "/app/events/#{entree.id}", wait: ATTENTE_SERVEUR
  end

  test "une ligne des signets ouvre l'élément mis en signet" do
    marque = evenement_a_venir!("Bouture de cassis")
    Bookmark.create!(user: @user, bookmarkable: marque)
    sign_in_as @user
    visit root_path(ancienne: 1)

    ouvrir_panneau!("bookmarks")
    assert_selector "[data-testid=tray-row]", text: "Bouture de cassis", wait: ATTENTE_SERVEUR
    ligne = find("[data-testid=tray-row]", text: "Bouture de cassis")
    # `everything_item_path` est un helper de VUE, pas une route : on lit la
    # destination sur le lien lui-même, ce qui prouve aussi qu'elle est posée.
    destination = URI.parse(ligne[:href]).path
    js_click "[data-testid=tray-row]", text: "Bouture de cassis"

    # On a QUITTÉ l'accueil : sans ça, le test passerait sur le seul texte du
    # panneau, qui porte déjà le titre du signet — il l'a fait, et c'est la
    # contre-épreuve qui l'a montré.
    assert_current_path destination, wait: ATTENTE_SERVEUR
    refute_content_missing!
    assert_text "Bouture de cassis"
  end

  test "une ligne de « Mon activité » ouvre l'objet dont elle parle" do
    enregistrement = evenement_a_venir!("Taille des fruitiers")
    Event.create!(bucket: enregistrement.bucket, target: enregistrement,
                  actor: @user, action: "created", created_at: 1.minute.ago)
    sign_in_as @user
    visit root_path(ancienne: 1)

    ouvrir_panneau!("my-activity")
    assert_selector "[data-testid=my-activity-link]", wait: ATTENTE_SERVEUR
    cible = first("[data-testid=my-activity-link][href]")
    destination = URI.parse(cible[:href]).path
    js_click "[data-testid=my-activity-link][href]", match: :first

    assert_current_path destination, wait: ATTENTE_SERVEUR
    refute_content_missing!
  end

  private

  # Turbo écrit CE texte quand un frame nommé est absent de la réponse. On le
  # cherche tel quel : c'est le symptôme exact que Michael a lu à l'écran.
  def refute_content_missing!
    assert_no_text "Content missing", wait: ATTENTE_SERVEUR
    assert_no_text "Contenu manquant"
  end

  # Le clic sur l'onglet peut se perdre en headless (#696) ; on rouvre le
  # `details` comme le ferait le second clic, exactement comme les bancs voisins.
  def ouvrir_panneau!(nom)
    find("[data-testid=tray-toggle-#{nom}]").click
    unless has_selector?("[data-testid=tray-panel-#{nom}] a", wait: ATTENTE_SERVEUR)
      page.execute_script("const d = document.querySelector('[data-testid=tray-#{nom}]'); if (d && !d.open) d.open = true")
    end
  end

  # Un événement à venir, DANS le hub du user et avec lui en participant :
  # les trois conditions que `MyEventsController#tray` exige réellement.
  #
  # #1360 (ISC-1433) — CES DEUX JOURS SONT PORTEURS, ne les ramenez pas à des
  # heures. `tray` est une surface bornée à la JOURNÉE : elle ne garde que
  # `Time.current.beginning_of_day .. 7.days.from_now.end_of_day`. Une borne
  # exprimée en JOURS ne peut pas franchir ces bords par le seul effet de
  # l'heure — deux jours de marge sous le bord bas, cinq au-dessus du bord haut —
  # alors qu'une borne en minutes le ferait dès 23h40. C'est pour ça que ce banc
  # n'a pas eu à figer son instant là où ses voisins l'ont fait. Registre des
  # verdicts : `test/integration/bornes_de_journee_lint_test.rb`.
  def evenement_a_venir!(titre)
    projet = Project.create!(hub: @hub, name: "Verger #{titre}", kind: "circle", creator: @user)
    projet.project_memberships.create!(user: @user)
    calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    enregistrement = Recording.compose!(bucket: projet, creator: @user, parent: calendrier,
      recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 10)), title: titre)
    enregistrement.recordable.designate_participants!([ @user.id ])
    enregistrement
  end

  public

  test "sur téléphone, les panneaux sont atteignables et ne débordent pas" do
    page.driver.browser.manage.window.resize_to(*MOBILE)
    sign_in_as @user
    visit root_path(ancienne: 1)

    # Ces quatre-là étaient purement absents du téléphone avant (hidden sm:inline).
    assert_selector "[data-testid=tray-toggle-events]", visible: true

    find("[data-testid=tray-toggle-events]").click
    assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR

    box = page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector('[data-testid="tray-panel-events"]').getBoundingClientRect();
               return { left: r.left, right: r.right, vw: window.innerWidth }; })()
    JS
    assert box["left"] >= -1, "le panneau déborde à gauche (#{box.inspect})"
    assert box["right"] <= box["vw"] + 1, "le panneau déborde à droite (#{box.inspect})"

    screenshot_fullpage("my-bar-tray-mobile")
  end
end
