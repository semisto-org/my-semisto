require "application_system_test_case"

# ── #1035 — CE QUE SEUL LE NAVIGATEUR PEUT DIRE (ISC-891→896) ─────────────────
#
# Quatre choses que le rendu serveur ne prouve pas :
#
#   · la LARGEUR RENDUE de la courbe du hill chart — c'est une géométrie, elle se
#     mesure, elle ne se lit pas dans le balisage (ISC-891) ;
#   · qu'un point déplacé se voie SANS RECHARGEMENT, chez celui qui l'a bougé
#     comme chez les autres lecteurs (ISC-892) ;
#   · qu'un repli s'OUVRE vraiment — le piège du dépôt est un disclosure imbriqué
#     que des sélecteurs descendants gardent invisible ; on mesure donc la
#     VISIBILITÉ, on ne relit pas le JavaScript (ISC-893/896) ;
#   · que l'échéance se saisisse dans UN champ (la plage de dates d'ISC-895 est
#     retirée le 2026-10-27).
#
# Le mobile est émulé par CDP à 390 px : `resize_to` ment sous 500 px sur ce
# projet (leçon consignée dans VISUAL-PARITY), et une mesure de largeur qui
# mentirait sur le viewport ne prouverait rien du tout.
class TodosetRetours1035SystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Préparation du terrain")
    @autre = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Mise en œuvre")
    Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                       recordable: Todo.new, title: "Commander le paillage")
  end

  def suivre!(liste, position:, couleur: 0)
    liste.recordable.update!(tracked_on_hill: true, hill_position: position,
                             hill_color: Todolist::HILL_COLORS[couleur])
  end

  # La mesure d'ISC-891 : largeur rendue de la COURBE rapportée à celle du bloc
  # et à celle de sa voie de dessin (le bloc moins ses 20 px de padding).
  MESURE_COURBE = <<~JS.freeze
    (() => {
      const bloc = document.querySelector('[data-testid="hill-chart"]')
      const plan = document.querySelector('[data-testid="hill-plot"]')
      const courbe = document.querySelector('[data-testid="hill-curve"]')
      if (!bloc || !plan || !courbe) return null
      const b = bloc.getBoundingClientRect()
      const p = plan.getBoundingClientRect()
      const c = courbe.getBoundingClientRect()
      return { bloc: b.width, voie: p.width, courbe: c.width,
               sur_bloc: c.width / b.width, sur_voie: c.width / p.width,
               debordement: document.documentElement.scrollWidth - document.documentElement.clientWidth }
    })()
  JS

  def mesurer_la_courbe
    m = page.evaluate_script(MESURE_COURBE)
    assert m, "le bloc du hill chart doit être à l'écran pour être mesuré"
    m
  end

  # ══ ISC-891 — LA COURBE OCCUPE TOUTE LA LARGEUR ═════════════════════════════

  test "la courbe s'étale sur toute la largeur du bloc, au bureau comme à 390 px" do
    suivre!(@liste, position: 22)
    suivre!(@autre, position: 78, couleur: 2)
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector "[data-testid=hill-chart]", wait: ATTENTE_SERVEUR

    bureau = mesurer_la_courbe
    puts "\n[ISC-891] desktop 1440 — bloc #{bureau['bloc'].round(1)} px · " \
         "voie #{bureau['voie'].round(1)} px · courbe #{bureau['courbe'].round(1)} px · " \
         "courbe/voie #{(bureau['sur_voie'] * 100).round(1)} % · " \
         "courbe/bloc #{(bureau['sur_bloc'] * 100).round(1)} %"
    assert_operator bureau["sur_voie"], :>, 0.99,
      "la courbe doit remplir sa voie de dessin — c'est le défaut relevé par Michael"
    assert_operator bureau["sur_bloc"], :>, 0.9,
      "et le bloc n'a que ses 20 px de padding de chaque côté"

    telephone = nil
    en_mobile do
      assert_selector "[data-testid=hill-chart]", wait: ATTENTE_SERVEUR
      telephone = mesurer_la_courbe
      puts "[ISC-891] mobile 390 — bloc #{telephone['bloc'].round(1)} px · " \
           "voie #{telephone['voie'].round(1)} px · courbe #{telephone['courbe'].round(1)} px · " \
           "courbe/voie #{(telephone['sur_voie'] * 100).round(1)} % · " \
           "courbe/bloc #{(telephone['sur_bloc'] * 100).round(1)} %"
    end
    assert_operator telephone["sur_voie"], :>, 0.99
    assert_equal 0, telephone["debordement"].to_i,
      "à 390 px, l'écran ne déborde pas horizontalement"

    # Les étiquettes des deux points restent DANS le cadre, aux deux bouts de la
    # colline : c'est pour ça qu'elles s'ancrent à gauche sous 20 % et à droite
    # au-delà de 80 %.
    assert_selector "[data-testid=hill-dot]", count: 2
    assert_text "Préparation du terrain"
    assert_text "Mise en œuvre"
  end

  # ══ ISC-892 — SANS RECHARGEMENT ═════════════════════════════════════════════

  test "déplacer un point met la page à jour sans la recharger, pour celui qui l'a bougé" do
    suivre!(@liste, position: 20)
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector "[data-testid=hill-dot][data-position='20']", wait: ATTENTE_SERVEUR

    # LE TÉMOIN DE NON-RECHARGEMENT : un global posé sur le document. Un
    # rechargement de page l'emporterait ; s'il survit, la page n'a pas été
    # rechargée — c'est exactement le geste que Michael devait faire à la main.
    page.execute_script("window.__pasDeRechargement = true")

    click_link I18n.t("ui.hill_update")
    assert_selector "[data-testid=hill-composer]", wait: ATTENTE_SERVEUR
    # Le glisser lui-même (géométrie pointer) n'est pas pilotable de façon
    # fiable sous selenium ; on écrit la position dans le champ que le glisser
    # remplit, puis on soumet — le CHEMIN prouvé est celui de la diffusion.
    page.execute_script(<<~JS)
      const f = document.querySelector("[data-testid='hill-composer'] form")
      f.querySelector("input[name^='positions']").value = "78"
      f.requestSubmit()
    JS

    assert_selector "[data-testid=hill-dot][data-position='78']", wait: ATTENTE_SERVEUR
    assert page.evaluate_script("window.__pasDeRechargement === true"),
      "la page ne doit pas avoir été rechargée : c'est tout l'objet du retour de Michael"
    assert_equal 78, @liste.recordable.reload.hill_position
  end

  test "un point déplacé AILLEURS arrive tout seul sur la page ouverte" do
    suivre!(@liste, position: 20)
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector "[data-testid=hill-dot][data-position='20']", wait: ATTENTE_SERVEUR
    page.execute_script("window.__pasDeRechargement = true")

    # L'écriture vient du MODÈLE, hors de toute requête web — c'est la garantie
    # que la diffusion ne dépend pas du contrôleur : l'API et un job la portent
    # aussi bien.
    @liste.recordable.update!(hill_position: 55)

    assert_selector "[data-testid=hill-dot][data-position='55']", wait: 10
    assert page.evaluate_script("window.__pasDeRechargement === true")
  end

  test "suivre une première liste fait apparaître la colline sans rechargement" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_no_selector "[data-testid=hill-chart]"
    page.execute_script("window.__pasDeRechargement = true")

    @liste.recordable.update!(tracked_on_hill: true, hill_position: 15,
                              hill_color: Todolist::HILL_COLORS.first)

    assert_selector "[data-testid=hill-chart]", wait: 10,
      text: /#{Regexp.escape(I18n.t("ui.hill_figuring"))}/
    assert page.evaluate_script("window.__pasDeRechargement === true"),
      "le conteneur vide était bien là pour recevoir la colline"
  end

  # ══ ISC-893 — LES TÂCHES LIBRES ═════════════════════════════════════════════
  #
  # ON MESURE LA VISIBILITÉ, on ne relit pas le JavaScript : le piège du dépôt
  # est un repli imbriqué qui ne s'ouvre jamais parce qu'un sélecteur DESCENDANT
  # de `motion/panneaux.css` le garde masqué. Un `assert_selector` sur un nœud
  # présent mais invisible passerait ; `visible: true` et `elementFromPoint` ne
  # passent pas.

  test "le champ des tâches libres se déplie au clic, et il est vraiment atteignable" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector "[data-testid=loose-todo-trigger]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=loose-todo-input]", visible: true

    deplier!("[data-testid=loose-todo-trigger]", "[data-testid=loose-todo-input]")
    champ = find("[data-testid=loose-todo-input]", visible: true, wait: ATTENTE_SERVEUR)

    # `elementFromPoint` plutôt qu'`assert_selector` : un conteneur en
    # `overflow-x: auto` force `overflow-y: auto` et ROGNE ce qu'il déborde —
    # le nœud serait « présent et visible » tout en étant hors d'atteinte.
    dessus = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('[data-testid="loose-todo-input"]')
        const r = el.getBoundingClientRect()
        const cible = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
        return cible === el || el.contains(cible)
      })()
    JS
    assert dessus, "le champ doit être cliquable là où il s'affiche, pas seulement présent"

    champ.set("Rappeler la pépinière")
    champ.native.send_keys(:return)
    # Le geste ramène à la racine des Tâches, que la v1 ne sert plus que sous `?ancienne=1` : on attend l'écriture,
    # puis on relit la page v1.
    attendre_en_base!("la tâche libre n'est pas créée") { Recording.exists?(title: "Rappeler la pépinière") }
    visit todoset_path(@set, ancienne: 1)
    assert_text "Rappeler la pépinière", wait: ATTENTE_SERVEUR
  end

  # ══ L'ÉCHÉANCE EST UNE DATE (2026-10-27) ════════════════════════════════════

  test "on saisit l'échéance dans un seul champ" do
    sign_in_as @user
    visit todoset_path(@set, nouvelle_tache: @liste.id, ancienne: 1)
    assert_selector "[data-testid=todo-add-form]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=todo-add-starts]"

    find("[data-testid=todo-add-title]").set("Semaine de chantier")
    # `Date` et non une chaîne ISO : un `<input type=date>` se saisit par
    # SEGMENTS, dans l'ordre de la locale du navigateur (mesuré).
    find("[data-testid=todo-add-due]").set(Date.new(2026, 9, 18))
    find("[data-testid=todo-add-submit]").click

    # Le geste ramène à la racine des Tâches, que la v1 ne sert plus que sous `?ancienne=1` : on attend l'écriture.
    attendre_en_base!("la tâche n'est pas créée") { Recording.exists?(title: "Semaine de chantier") }
    creee = Recording.find_by(title: "Semaine de chantier")
    assert creee
    assert_equal Date.new(2026, 9, 18), creee.recordable.due_on
  end

  # ══ ISC-896 — NOTES ET SOUS-TÂCHES ══════════════════════════════════════════

  test "notes et sous-tâches sont repliées, et s'ouvrent VRAIMENT au clic" do
    sign_in_as @user
    visit todoset_path(@set, nouvelle_tache: @liste.id, ancienne: 1)
    assert_selector "[data-testid=todo-add-form]", wait: ATTENTE_SERVEUR

    assert_no_selector "[data-testid=todo-add-notes]", visible: true
    assert_no_selector "[data-testid=todo-add-subtask]", visible: true

    # Les SOUS-TÂCHES d'abord, les NOTES ensuite — et chacune par un clic rejoué :
    # déplier les notes monte un éditeur Lexxy dont l'arrivée décale la page, et
    # un clic dont la cible bouge entre le calcul des coordonnées et le geste
    # part dans le vide SANS lever d'erreur (attrapé ici même, une fois).
    deplier!("[data-testid=todo-add-subtasks-trigger]", "[data-testid=todo-add-subtask]")
    deplier!("[data-testid=todo-add-notes-trigger]", "[data-testid=todo-add-notes]")
    # Le formulaire déplié porte bien les trois champs de Basecamp.
    assert_selector "select[name='todo[subtask_assignee_ids][]']", visible: true
    assert_selector "input[name='todo[subtask_due_ons][]']", visible: true
    assert_selector "[data-testid=todo-add-subtask-add]", visible: true
    assert_selector "[data-testid=todo-add-subtask-cancel]", visible: true

    # « Ajouter la sous-tâche » ouvre la rangée suivante — la sous-tâche est
    # COMMISE avec la tâche : un formulaire imbriqué dans un formulaire n'existe
    # pas en HTML. La rangée clonée porte bien ses TROIS champs, sans quoi les
    # tableaux parallèles se décaleraient à la première ligne ajoutée.
    find("[data-testid=todo-add-subtask-add]").click
    assert_selector "[data-subtask-rows-row]", count: 2, wait: ATTENTE_SERVEUR
    assert_selector "input[name='todo[subtask_titles][]']", count: 2
    assert_selector "select[name='todo[subtask_assignee_ids][]']", count: 2
    assert_selector "input[name='todo[subtask_due_ons][]']", count: 2

    # Et « Annuler » referme vraiment (mesuré par la visibilité, pas par le JS).
    find("[data-testid=todo-add-subtask-cancel]").click
    assert_no_selector "[data-testid=todo-add-subtask]", visible: true
  end

  test "une tâche qui porte déjà des notes les montre dépliées" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                              recordable: Todo.new, title: "Réserver la remorque")
    todo.recordable.update!(notes: "<div>Chez le voisin, pas au dépôt.</div>")
    sign_in_as @user
    visit todoset_path(@set, edition: todo.id, ancienne: 1)
    assert_selector "[data-testid=todo-edit-form]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=todo-edit-notes]", visible: true,
      wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=todo-edit-notes-trigger]", visible: true
  end

  # ══ ISC-889 — LE ••• DE LA PAGE, VRAIMENT ATTEIGNABLE ═══════════════════════

  test "le ••• de la page s'ouvre et ses entrées sont cliquables, au bureau et à 390 px" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector "h1", text: @set.title, wait: ATTENTE_SERVEUR

    ouvrir_le_menu_de_page
    assert_selector "[data-testid=todoset-menu-notify]", visible: true
    assert_selector "[data-testid=todoset-menu-hill-settings]", visible: true
    assert_selector "[data-testid=todoset-copy-link]", visible: true
    assert_selector "[data-testid=todoset-menu-move]", visible: true
    assert atteignable?("[data-testid=todoset-menu-move]"),
      "un conteneur en overflow rognerait le panneau : on vise le pixel, pas le nœud — " \
      "#{diagnostic('[data-testid=todoset-menu-move]')}"

    en_mobile do
      visit todoset_path(@set, ancienne: 1)
      assert_selector "h1", text: @set.title, wait: ATTENTE_SERVEUR
      ouvrir_le_menu_de_page
      assert atteignable?("[data-testid=todoset-menu-hill-settings]"),
        "à 390 px non plus le menu ne doit pas être rogné — #{diagnostic('[data-testid=todoset-menu-hill-settings]')}"
      assert_equal 0, page.evaluate_script(
        "document.documentElement.scrollWidth - document.documentElement.clientWidth"),
        "et l'écran ne déborde pas horizontalement"
    end
  end

  # Les paramètres du hill chart sont une section de la page React de la colline : le menu de la
  # page des tâches (v1) y mène. Suivre et ne plus suivre une liste : `Colline.test.tsx`.
  test "« Paramètres du hill chart » s'ouvre depuis le menu, dans l'app React" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    ouvrir_le_menu_de_page
    find("[data-testid=todoset-menu-hill-settings]").click

    assert_current_path "/app/projets/#{@set.bucket_id}/taches/hill-chart", wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "Hill Chart", wait: ATTENTE_SERVEUR
  end

  # Le contrôle de débordement du rendu mobile de l'ancien écran des paramètres, porté sur la page
  # React qui l'a remplacé : la section « Listes suivies » tient à 390 px.
  test "la section des listes suivies de la colline tient à 390 px, sans débordement" do
    sign_in_as @user
    bascule_sur_le_hub!
    en_mobile do
      visit "/app/projets/#{@set.bucket_id}/taches/hill-chart"
      assert_selector "[data-testid=hill-settings-lists] li", count: 2, wait: ATTENTE_SERVEUR
      assert_equal 0, page.evaluate_script(
        "document.documentElement.scrollWidth - document.documentElement.clientWidth"),
        "la page de la colline ne déborde pas horizontalement à 390 px"
    end
  end

  private

  # `session[:hub_id]` décide du hub que lit l'app React : on le pose par l'écran des hubs, comme
  # `mes_boosts_v2_test`.
  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  # Déplier un `<details>` et le PROUVER par la visibilité de ce qu'il contient.
  # On rejoue le clic tant que le repli n'est pas ouvert : c'est une CONDITION
  # qu'on attend, pas une durée qu'on parie.
  def deplier!(declencheur, attendu)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_SERVEUR
    loop do
      begin
        find(declencheur, visible: true, wait: 1).click
      rescue *VOLATILES, Capybara::ElementNotFound
        nil
      end
      return if has_selector?(attendu, visible: true, wait: 1)
      next if Process.clock_gettime(Process::CLOCK_MONOTONIC) <= limite

      flunk("le repli #{declencheur} ne s'ouvre pas — #{diagnostic(declencheur)}")
    end
  end

  def ouvrir_le_menu_de_page
    barre = find("h1", text: @set.title).find(:xpath, "..")
    barre.all("[data-testid=overflow-trigger]").last.click
  end

  # Ce qui recouvre (ou rogne) un élément, dit en clair — un `false` nu ne
  # permettrait pas de distinguer « hors du cadre » de « sous un autre nœud ».
  def diagnostic(selecteur)
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('#{selecteur}')
        if (!el) return "absent du DOM"
        const r = el.getBoundingClientRect()
        const x = r.left + r.width / 2, y = r.top + r.height / 2
        const cible = document.elementFromPoint(x, y)
        return JSON.stringify({
          rect: [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)],
          point: [Math.round(x), Math.round(y)],
          vue: [window.innerWidth, window.innerHeight],
          dessus: cible ? (cible.tagName + " " + (cible.className || "")).slice(0, 140) : null
        })
      })()
    JS
  end

  def atteignable?(selecteur)
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('#{selecteur}')
        if (!el) return false
        const r = el.getBoundingClientRect()
        if (r.width === 0 || r.height === 0) return false
        const cible = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
        return !!cible && (cible === el || el.contains(cible) || cible.contains(el))
      })()
    JS
  end
end
