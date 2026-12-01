require "application_system_test_case"

# Phase 12 T5 — le RELEVÉ D'ACTIONS au navigateur, de bout en bout.
#
# Deux moments, deux preuves :
#   • PENDANT (ISC-813) — le panneau remplit l'emplacement de la sidebar posé en
#     T3, un simple membre relève une action sans quitter la page, et « réglé en
#     séance » fait le tour COMPLET : fetch + jeton CSRF de la page → 204 →
#     diffusion Turbo → DOM. Rien ne revient par la réponse du POST, donc si la
#     ligne se coche à l'écran, c'est que la boucle entière a tourné.
#   • APRÈS (ISC-814) — « Le tri des actions » : la modale de promotion s'ouvre
#     dans sa frame, ne propose QUE les projets du promoteur, laisse « Pour
#     quand ? » VIDE, et son envoi fait naître un VRAI to-do de la spine — la
#     modale quitte l'écran, la ligne pointe vers le to-do, le lien y mène.
#
# Sert aussi de banc de captures pour la PR.
class MeetingActionsTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub courant d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que meeting_mode_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two) # membre simple : c'est LUI qui prouve D2 au navigateur
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    # La cible de la promotion, ouverte à tous… et un projet fermé qui ne doit
    # JAMAIS apparaître dans la modale du lecteur.
    @cible, @liste = projet_avec_todos("Pépinière-école", access: "all_access")
    @ferme, @liste_fermee = projet_avec_todos("Comité restreint", access: "invite_only")
  end

  def projet_avec_todos(name, access:)
    projet = Project.create!(hub: @hub, name: name, kind: "circle", creator: @orga, access: access)
    todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
    liste = Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ projet, liste ]
  end

  def relever_action(texte)
    js_fill "meeting_action[body]", texte
    js_submit "[data-testid=meeting-action-submit]"
    assert_selector "[data-testid=meeting-action-body]", text: texte, wait: ATTENTE_SERVEUR
  end

  test "pendant : un simple membre relève une action dans la colonne de droite et la règle en séance" do
    @entry.start_meeting!(@orga)

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    # ISC-1052 (#1167) — le panneau a QUITTÉ la sidebar pour la colonne
    # principale : c'est l'objet de la séance, pas une annexe de marge.
    # Retour Michael (2026-10-26) : le panneau vit dans la colonne de droite.
    assert_selector "[data-testid=meeting-notes-column] [data-testid=meeting-actions-slot] [data-testid=meeting-actions-panel]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-sidebar] [data-testid=meeting-actions-slot]"
    assert_selector "[data-testid=meeting-actions-empty]", text: "Pas encore de tâche."
    # Retouche Michael (2026-09-21) : plus de phrase de pied, plus d'« en direct ».
    assert_no_selector "[data-testid=meeting-actions-hint]"

    # D2 — le lecteur n'organise rien, et relève quand même. Deux actions : la
    # seconde prouve que l'ajout se fait EN QUEUE.
    wait_for_stimulus("disclosure")
    js_click "[data-testid=meeting-actions-add-toggle]"
    assert_selector "[data-testid=meeting-action-body-field]", wait: ATTENTE_SERVEUR
    relever_action "Demander un second devis d'irrigation"
    relever_action "Recompter la caisse du bar"
    assert_equal [ "Demander un second devis d'irrigation", "Recompter la caisse du bar" ],
                 all("[data-testid=meeting-action-body]").map(&:text)
    devis = @entry.meeting_actions.find_by!(body: "Demander un second devis d'irrigation")
    assert_equal @lecteur, devis.created_by
    screenshot_fullpage("reunions-t5-pendant")

    # « Réglé en séance » — la boucle ENTIÈRE : fetch (jeton CSRF de la page) →
    # 204 → diffusion → DOM. La réponse ne rend rien, donc la coche à l'écran
    # est la preuve du tour complet.
    js_click "#row_meeting_action_#{devis.id} [data-testid=meeting-action-toggle]"
    assert_selector "#row_meeting_action_#{devis.id}[data-done='true']", wait: ATTENTE_SERVEUR
    assert_eventually(true) { devis.reload.done_inline? }

    # Et c'est dé-cochable — on se trompe de ligne.
    js_click "#row_meeting_action_#{devis.id} [data-testid=meeting-action-toggle]"
    assert_selector "#row_meeting_action_#{devis.id}[data-done='false']", wait: ATTENTE_SERVEUR
    assert_eventually(false) { devis.reload.done_inline? }
  end

  test "après : le tri des actions — la modale bornée aux projets du promoteur fait naître un vrai to-do" do
    Current.user = @lecteur
    action = @entry.meeting_actions.create!(body: "Lancer l'appel aux membres", created_by: @lecteur, owner: @orga)
    reglee = @entry.meeting_actions.create!(body: "Renvoyer le lien de l'album", created_by: @lecteur)
    reglee.settle!
    Current.user = nil
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    # Le tri (mockup Après) — plus de sidebar, la section vit dans la lecture.
    assert_selector "[data-testid=meeting-actions-triage]", text: /le tri des actions/i, wait: ATTENTE_SERVEUR
    assert_selector "#row_meeting_action_#{reglee.id} [data-testid=meeting-action-settled]", text: "Réglé en séance"
    assert_no_selector "#row_meeting_action_#{reglee.id} [data-testid=meeting-action-promote]"
    # ISC-1055 — le geste ne CRÉE plus, il RANGE : le libellé le dit.
    assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-promote]", text: "Ranger la tâche"
    screenshot_fullpage("reunions-t5-apres")

    # ISC-814 — la modale, chargée dans SA frame (D14 : on ne quitte pas la page).
    wait_for_stimulus("meeting-actions")
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-promote]"
    assert_selector "dialog[data-testid=meeting-actions-promote-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=promote-recap]", text: "Lancer l'appel aux membres"
    # Bornée aux accès DU PROMOTEUR : le projet invite_only n'est pas une option.
    assert_selector "[data-testid=promote-project] option[value='#{@liste.id}']", visible: :all
    assert_no_selector "[data-testid=promote-project] option[value='#{@liste_fermee.id}']", visible: :all
    # « Pour quand ? » VIDE — une échéance inventée serait un mensonge.
    assert_equal "", find("[data-testid=promote-due]").value
    # L'assigné pré-choisi est le porteur pressenti de l'action.
    assert_equal @orga.id.to_s, find("[data-testid=promote-assignee]").value
    screenshot_fullpage("reunions-t5-modale-promotion")

    js_submit "[data-testid=promote-submit]"

    # La modale quitte l'écran, la ligne pointe vers le to-do NÉ.
    assert_no_selector "dialog[data-testid=meeting-actions-promote-modal]", wait: ATTENTE_SERVEUR
    assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-todo-link]",
                    text: /Pépinière-école · Aménagements/, wait: ATTENTE_SERVEUR
    assert_eventually(true) { action.reload.promoted? }
    todo_recording = action.reload.todo_recording
    assert_equal @cible, todo_recording.bucket
    assert_equal @liste, todo_recording.parent
    assert_nil todo_recording.recordable.due_on, "aucune échéance inventée"
    assert_equal [ @orga.id ], todo_recording.recordable.assignee_ids

    # Le lien MÈNE au to-do : un vrai recordable de la spine, pas une étiquette.
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-todo-link]"
    assert_selector "[data-testid=todo-title]", text: "Lancer l'appel aux membres", wait: ATTENTE_SERVEUR
  end

  # ISC-1453/1454 (CA du 2026-09-21) — le sélecteur se CHERCHE (par le nom du
  # projet OU de la liste), et une LISTE NEUVE naît depuis la modale, la tâche
  # rangée dedans dans le même geste. Tout au navigateur : le filtre est du
  # JavaScript, et c'est lui qu'on prouve ici — le serveur l'est en intégration.
  test "ranger : le sélecteur se cherche par projet ou par liste, et une liste neuve naît depuis la modale" do
    @academy, @cursus = projet_avec_todos("Academy", access: "all_access")
    @cursus.update!(title: "Cursus 2026")
    # Le projet de la réunion a To-dos : l'action NAÎT avec sa tâche (ISC-1053),
    # et le geste est bien un RANGEMENT — aucune tâche ne doit naître ici.
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    Current.user = @lecteur
    action = @entry.meeting_actions.create!(body: "Relancer les inscriptions", created_by: @lecteur)
    Current.user = nil
    @entry.start_meeting!(@orga)

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    wait_for_stimulus("meeting-actions")
    # PENDANT la réunion, l'icône « Ranger » de la ligne n'est révélée qu'au
    # survol ; on passe par la modale de détail (le libellé, toujours visible),
    # dont le bouton « Ranger » ouvre la même modale — chemin du banc « centre ».
    ouvrir_la_modale_de_rangement(action)
    wait_for_stimulus("select-search", scope: "[data-testid=promote-project-picker]")

    # Le JS a pris la main : le bouton paraît, la liste est bâtie en lisant le
    # <select> — les en-têtes de groupe sont les PROJETS.
    js_click "[data-testid=promote-project-button]"
    assert_selector "[data-testid=promote-project-search]"
    within "[data-testid=promote-project-list]" do
      assert_text(/Academy/i)
      assert_text(/Pépinière-école/i)
      assert_text "Cursus 2026"
      assert_text "Aménagements"
    end
    screenshot_fullpage("reunions-ranger-recherche-ouverte")

    # Par le nom de la LISTE : seule « Cursus 2026 » reste, et le groupe vidé
    # (Pépinière-école) s'en va avec ses lignes.
    js_fill "promote-project-search", "curs"
    within "[data-testid=promote-project-list]" do
      assert_text "Cursus 2026"
      assert_no_text "Aménagements"
      assert_no_text(/Pépinière/i)
    end
    # Par le nom du PROJET : « pepiniere » (sans accent) remonte les listes de
    # la Pépinière-école, dont aucune ne porte ce mot.
    js_fill "promote-project-search", "pepiniere"
    within "[data-testid=promote-project-list]" do
      assert_text "Aménagements"
      assert_no_text "Cursus 2026"
    end
    screenshot_fullpage("reunions-ranger-recherche-filtree")
    js_click "[data-testid=promote-project-list] [data-value]:not([hidden])"
    assert_selector "[data-testid=promote-project-button]", text: "Aménagements"
    assert_equal @liste.id.to_s, find("[data-testid=promote-project]", visible: :all).value

    # ISC-1454 — le pli, le projet, le nom : la liste neuve PRIME sur le select.
    js_click "[data-testid=promote-new-list-toggle]"
    assert_selector "[data-testid=promote-new-list-name]"
    find("[data-testid=promote-new-list-project]").find("option[value='#{@academy.id}']").select_option
    js_fill "promote-new-list-name", "Rentrée 2026"
    screenshot_fullpage("reunions-ranger-liste-neuve")
    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 0 do
      js_submit "[data-testid=promote-submit]"
      assert_no_selector "dialog[data-testid=meeting-actions-promote-modal]", wait: ATTENTE_SERVEUR
      assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-todo-link]",
                      text: /Academy · Rentrée 2026/, wait: ATTENTE_SERVEUR
    end
    todo_recording = action.reload.todo_recording
    assert_equal @academy, todo_recording.bucket
    assert_equal "Rentrée 2026", todo_recording.parent.title
    assert_equal "Todolist", todo_recording.parent.recordable_type

    # La modale rouverte dit la nouvelle adresse, et la liste neuve s'y choisit.
    ouvrir_la_modale_de_rangement(action)
    assert_selector "[data-testid=promote-current-location]", text: "Aujourd'hui dans Academy · Rentrée 2026.",
                    wait: ATTENTE_SERVEUR
    assert_equal todo_recording.parent_id.to_s, find("[data-testid=promote-project]", visible: :all).value
  end

  # Retour Michael (2026-10-13) — au tri, une action SANS pastille « Reprise de
  # la dernière fois » voyait son titre réduit à un mot par ligne : la pilule
  # « Projet · Liste » et les boutons prenaient toute la rangée. Le titre doit
  # garder une vraie largeur, sur desktop comme au téléphone ; ce qui ne tient
  # plus à côté passe dessous.
  test "après : au tri, le titre d'une action garde sa largeur à côté de la pilule et des boutons" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    Current.user = @lecteur
    longue = @entry.meeting_actions.create!(created_by: @lecteur,
      body: "Mettre à jour l'article web sur les AFI pour parler de plantes de support")
    Current.user = nil
    assert longue.reload.promoted?, "le décor exige la pilule « Projet · Liste »"
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    ligne = "#row_meeting_action_#{longue.id}"
    assert_selector "#{ligne} [data-testid=meeting-action-todo-link]", wait: ATTENTE_SERVEUR
    assert_selector "#{ligne} [data-testid=meeting-action-promote]"

    titre = "document.querySelector('#{ligne} [data-testid=meeting-action-body]')"
    largeur_du_titre = -> { evaluate_script("#{titre}.getBoundingClientRect().width") }
    # Au téléphone, le titre prend TOUTE la ligne de son bloc : pastilles et
    # boutons sont passés dessous. (Un seuil en pixels y dépendrait du gabarit.)
    part_de_la_ligne = -> { evaluate_script("#{titre}.getBoundingClientRect().width / #{titre}.parentElement.getBoundingClientRect().width") }
    assert_operator largeur_du_titre.call, :>=, 250, "desktop : le titre est écrasé"
    en_mobile { assert_operator part_de_la_ligne.call, :>=, 0.95, "mobile : le titre ne prend pas sa ligne" }
    screenshot_fullpage("reunions-tri-titre-large")
  end

  def ouvrir_la_modale_de_rangement(action)
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-body]"
    assert_selector "dialog[data-testid=meeting-action-detail-modal][open]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=meeting-action-detail-ranger]"
    assert_selector "dialog[data-testid=meeting-actions-promote-modal][open]", wait: ATTENTE_SERVEUR
  end
end
