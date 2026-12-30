require "application_system_test_case"

# #876 — LE champ multi-membres, sur les surfaces qu'il unifie.
#
# Les événements ont leur propre banc (`schedule_participants_test`) ; l'écran des
# groupes est en React (sa page v1 redirige), et le geste au clavier qu'il prouvait
# (filtrer sans accent, ↓, Entrée) vit ici, sur « Assigné à ». Ce banc couvre les deux
# surfaces restantes — « Qui participe » d'un projet et « Assigné à » d'une
# tâche — et le REPLI SANS JS, qui n'a de sens qu'au navigateur.
class PeopleFieldTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @moi.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @moi.update!(full_name: "Michael Brasseur")

    @gens = [ "Maïlys Vanloo", "Mohammad Weberling", "Nadia Nouvelle" ].each_with_index.map do |name, i|
      u = User.create!(email_address: "p#{i}-876@terranova.test", password: "password-876-1234", full_name: name)
      Membership.create!(user: u, hub: @hub, role: "member")
      u
    end

    @projet = Project.create!(hub: @hub, name: "Jardin école", kind: "design", creator: @moi)
    @projet.project_memberships.find_or_create_by!(user: @moi)
    @gens.each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    list = Recording.compose!(bucket: @projet, creator: @moi, parent: todoset,
                               recordable: Todolist.new, title: "Chantier")
    @todo = Recording.compose!(bucket: @projet, creator: @moi, parent: list,
                               recordable: Todo.new, title: "Tailler les pommiers")
  end

  # #1344 — LA REPRISE A QUITTÉ CE FICHIER POUR LE HELPER.
  #
  # Ce banc portait sa propre boucle : elle rattrapait `StaleElementReference`,
  # réessayait jusqu'à une échéance, puis `flunk("« X » n'a jamais pu être
  # choisi")`. C'était le bon remède au mauvais endroit — un test sur deux cents
  # était protégé, et son `flunk` d'échéance se lisait comme une assertion
  # métier qui tombe, ce qui égarait le diagnostic une fois de plus. `js_click`
  # rejoue désormais le geste entier, `find` compris, pour tous les bancs.
  #
  # Ce qui reste ici est ce qui appartient vraiment à ce test : la FRAPPE (« le
  # champ filtre à la frappe » en est le sujet, on ne la contourne pas en posant
  # les valeurs par script) et l'oracle — le JETON, seul fait qui prouve que le
  # choix a été enregistré.
  #
  # DEUX CHOSES QUE LA DÉPOSE A RÉVÉLÉES, et que l'issue ne pouvait pas savoir.
  #
  # 1. L'option est câblée en `mousedown->people-picker#pick`
  #    (people_picker_controller.js, l. 259 et 272) : elle se choisit à
  #    l'ENFONCEMENT, avant qu'un clic existe. Un `el.click()` nu ne la touche
  #    pas, et le banc rougit alors sur le JETON absent — loin de la cause
  #    (mesuré : « expected to find [data-token] 1 time but there were no
  #    matches »). D'où `evenement: "mousedown"`.
  # 2. Le clic NATIF ne convient pas non plus : l'option est un `<li>`, que
  #    chromedriver déclare « element not interactable » dès qu'il bouge —
  #    vingt secondes de reprises pour rien, relevé au banc complet du
  #    2026-09-20. Le geste scripté n'a pas cette faiblesse, et le garde de
  #    `js_click` reste plus strict qu'un clic natif : il refuse ce qu'une
  #    personne ne pourrait pas atteindre.
  #
  # On VISE PAR LE TEXTE parce que la liste peut se re-remplir entre l'attente
  # et le geste — le champ perd le focus, le filtre se vide, les quatre options
  # reviennent — et le sélecteur seul deviendrait ambigu.
  def choisir!(field, filter, expected, aimed_tokens)
    field.send_keys(filter)
    assert_selector "[data-testid='todo-assignees-list'] [role=option]", count: 1, text: expected,
                    wait: ATTENTE_SERVEUR
    js_click "[data-testid='todo-assignees-list'] [role=option]", text: expected, evenement: "mousedown"
    assert_selector "[data-testid='todo-assignees-field'] [data-token]", count: aimed_tokens,
                    wait: ATTENTE_SERVEUR
  end

  test "« Assigné à » d'une tâche : le champ filtre à la frappe et pose des jetons" do
    sign_in_as @moi
    visit todo_path(@todo, ancienne: 1)
    # Le repli est DÉPLIÉ tant que personne n'est assigné : le cas le plus
    # courant ne doit pas coûter un clic de découverte.
    assert_selector "[data-testid='todo-assignees-details'][open]"
    assert_selector "[data-testid='todo-assignees-input']", wait: ATTENTE_SERVEUR
    screenshot_fullpage("876-tache-assignes")

    field = find("[data-testid='todo-assignees-input']")
    field.click

    # #1085 — le libellé affiché est le PRÉNOM ; on l'attend donc, et non plus le
    # nom de famille. Ce que ce test doit continuer de prouver, c'est qu'on TROUVE
    # la personne : la frappe reste sans accent (ISC-630).
    choisir!(field, "mailys", "Maïlys", 1)
    # …et par le NOM DE FAMILLE — « Weberling » n'est plus affiché nulle part depuis
    # #1085, et c'est LA condition posée par Michael le 2026-09-03 en arbitrant
    # le prénom seul : sans elle, on ne peut plus chercher quelqu'un dont on
    # n'a que le nom en tête. Rouge tant que `data-search` ne porte pas le nom
    # complet — le filtre n'interrogeait que le libellé affiché.
    choisir!(field, "Weberling", "Mohammad", 2)
    assert_selector "[data-testid='todo-assignees-field'] [data-token]", count: 2

    js_submit "[data-testid='todo-assignees-submit']"
    assert_selector "body", wait: ATTENTE_SERVEUR
    assert_eventually([ "Maïlys Vanloo", "Mohammad Weberling" ]) { @todo.recordable.reload.assignees.map(&:full_name).sort }
  end

  # Le geste au CLAVIER, que prouvait le banc des groupes avant qu'ils passent en React :
  # filtrer sans accent, descendre sur l'option, valider avec Entrée pose le jeton.
  test "« Assigné à » : au clavier, ↓ puis Entrée choisit l'option filtrée" do
    sign_in_as @moi
    visit todo_path(@todo, ancienne: 1)
    field = find("[data-testid='todo-assignees-input']", wait: ATTENTE_SERVEUR)
    field.click
    field.send_keys("mailys")
    assert_selector "[data-testid='todo-assignees-list'] [role=option]", count: 1, text: "Maïlys", wait: ATTENTE_SERVEUR
    field.send_keys(:arrow_down, :enter)
    assert_selector "[data-testid='todo-assignees-field'] [data-token]", count: 1, wait: ATTENTE_SERVEUR
  end

  # Saisie déterministe dans le combobox : on pose la valeur et on émet `input`,
  # exactement ce que fait une frappe. Le clavier headless perd des caractères —
  # le « @ » d'une adresse en particulier (même cause que `js_fill`).
  def tape(selector, text)
    page.execute_script(<<~JS, find(selector), text)
      const el = arguments[0]
      el.focus()
      el.value = arguments[1]
      el.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end
end
