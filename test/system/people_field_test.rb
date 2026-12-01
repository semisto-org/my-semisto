require "application_system_test_case"

# #876 — LE champ multi-membres, sur les surfaces qu'il unifie.
#
# Les événements ont leur propre banc (`schedule_participants_test`) et les
# groupes le leur (`hub_settings_groups_test`) ; celui-ci couvre les deux
# surfaces restantes — « Qui participe » d'un projet et « Assigné à » d'une
# tâche — et le REPLI SANS JS, qui n'a de sens qu'au navigateur.
class PeopleFieldTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @moi.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @moi.update!(full_name: "Michael Brasseur")

    @gens = [ "Maïlys Vanloo", "Mohammad Weberling", "Nadia Nouvelle" ].each_with_index.map do |nom, i|
      u = User.create!(email_address: "p#{i}-876@terranova.test", password: "password-876-1234", full_name: nom)
      Membership.create!(user: u, hub: @hub, role: "member")
      u
    end

    @projet = Project.create!(hub: @hub, name: "Jardin école", kind: "design", creator: @moi)
    @projet.project_memberships.find_or_create_by!(user: @moi)
    @gens.each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    liste = Recording.compose!(bucket: @projet, creator: @moi, parent: todoset,
                               recordable: Todolist.new, title: "Chantier")
    @todo = Recording.compose!(bucket: @projet, creator: @moi, parent: liste,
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
  def choisir!(champ, filtre, attendu, jetons_vises)
    champ.send_keys(filtre)
    assert_selector "[data-testid='todo-assignees-list'] [role=option]", count: 1, text: attendu,
                    wait: ATTENTE_SERVEUR
    js_click "[data-testid='todo-assignees-list'] [role=option]", text: attendu, evenement: "mousedown"
    assert_selector "[data-testid='todo-assignees-field'] [data-token]", count: jetons_vises,
                    wait: ATTENTE_SERVEUR
  end

  test "« Assigné à » d'une tâche : le champ filtre à la frappe et pose des jetons" do
    sign_in_as @moi
    visit todo_path(@todo)
    # Le repli est DÉPLIÉ tant que personne n'est assigné : le cas le plus
    # courant ne doit pas coûter un clic de découverte.
    assert_selector "[data-testid='todo-assignees-details'][open]"
    assert_selector "[data-testid='todo-assignees-input']", wait: ATTENTE_SERVEUR
    screenshot_fullpage("876-tache-assignes")

    champ = find("[data-testid='todo-assignees-input']")
    champ.click

    # #1085 — le libellé affiché est le PRÉNOM ; on l'attend donc, et non plus le
    # nom de famille. Ce que ce test doit continuer de prouver, c'est qu'on TROUVE
    # la personne : la frappe reste sans accent (ISC-630).
    choisir!(champ, "mailys", "Maïlys", 1)
    # …et par le NOM DE FAMILLE — « Weberling » n'est plus affiché nulle part depuis
    # #1085, et c'est LA condition posée par Michael le 2026-09-03 en arbitrant
    # le prénom seul : sans elle, on ne peut plus chercher quelqu'un dont on
    # n'a que le nom en tête. Rouge tant que `data-search` ne porte pas le nom
    # complet — le filtre n'interrogeait que le libellé affiché.
    choisir!(champ, "Weberling", "Mohammad", 2)
    assert_selector "[data-testid='todo-assignees-field'] [data-token]", count: 2

    js_submit "[data-testid='todo-assignees-submit']"
    assert_selector "body", wait: ATTENTE_SERVEUR
    assert_eventually([ "Maïlys Vanloo", "Mohammad Weberling" ]) { @todo.recordable.reload.assignees.map(&:full_name).sort }
  end

  test "« Qui participe » d'un projet : le même champ, avec l'invitation par e-mail" do
    sign_in_as @moi
    visit project_people_path(@projet)
    assert_selector "[data-testid='invite-people-input']", wait: ATTENTE_SERVEUR
    screenshot_fullpage("876-projet-qui-participe")

    # C'est la seule surface où une adresse inconnue devient une option.
    tape "[data-testid='invite-people-input']", "inconnu@exemple.org"
    assert_selector "[data-testid='invite-people-list'] [role=option]", text: "inconnu@exemple.org"
  end

  test "le repli sans JS reste soumettable : le <select multiple> est là et porte le bon name" do
    # Sans le contrôleur connecté, c'est le `<select multiple>` qui soumet. On le
    # vérifie à la SOURCE : il est dans le DOM, il porte le bon `name`, et c'est
    # bien le contrôleur qui le masque — pas le serveur qui l'omet.
    sign_in_as @moi
    visit project_people_path(@projet)
    assert_selector "[data-testid='invite-people-input']", wait: ATTENTE_SERVEUR

    presence = page.evaluate_script(<<~JS)
      (() => {
        const s = document.querySelector("[data-testid='invite-people-fallback']")
        return s ? { name: s.getAttribute("name"), multiple: s.multiple, disabled: s.disabled } : null
      })()
    JS
    assert_equal "user_ids[]", presence["name"]
    assert presence["multiple"], "le secours est bien un choix MULTIPLE"
    assert presence["disabled"], "…et il est neutralisé une fois le JS connecté, pour ne pas doubler le lot"
  end

  # Saisie déterministe dans le combobox : on pose la valeur et on émet `input`,
  # exactement ce que fait une frappe. Le clavier headless perd des caractères —
  # le « @ » d'une adresse en particulier (même cause que `js_fill`).
  def tape(selector, texte)
    page.execute_script(<<~JS, find(selector), texte)
      const el = arguments[0]
      el.focus()
      el.value = arguments[1]
      el.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end
end
