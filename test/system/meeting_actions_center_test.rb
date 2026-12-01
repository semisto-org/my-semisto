require "application_system_test_case"

# ISC-1052→1058 (#1167) — LES ACTIONS AU CENTRE, au navigateur, de bout en bout.
#
# Ce que ce banc prouve, et qu'aucun test d'intégration ne peut prouver :
#   • ISC-1052 — le composer d'action est ATTEIGNABLE. Pas « présent dans le
#     HTML » : mesuré au pixel, sur un viewport 1440×900, sans défilement
#     horizontal et en un seul défilement vertical court. C'est le critère
#     que le retour d'usage du 2026-09-09 a dicté, et c'est une propriété de
#     mise en page, pas de balisage.
#   • le PARCOURS complet d'une réunion : créer une action → elle porte déjà sa
#     tâche → ouvrir son détail → ajouter une sous-tâche → la ranger dans un
#     autre projet → la supprimer avec confirmation.
#
# Sert aussi de banc de captures pour la PR (desktop 1440 + mobile 390).
class MeetingActionsCenterTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    # LE décor de cette tranche : le projet de la réunion a un outil To-dos,
    # donc chaque action naît avec sa tâche (ISC-1053).
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.from_now),
                                    title: "Weekly Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @cible, @liste = projet_avec_todos("Pépinière-école")
  end

  def projet_avec_todos(name, access: "all_access")
    projet = Project.create!(hub: @hub, name: name, kind: "circle", creator: @orga, access: access)
    todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
    liste = Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ projet, liste ]
  end

  test "ISC-1052 — sur 1440×900, le composer d'action est atteignable sans défilement horizontal" do
    @entry.start_meeting!(@orga)
    Current.user = @orga
    @entry.meeting_actions.create!(body: "Demander un second devis d'irrigation", created_by: @orga, owner: @lecteur)
    Current.user = nil

    page.driver.browser.manage.window.resize_to(1440, 900)
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-actions-panel]", wait: ATTENTE_SERVEUR

    # LE critère, mesuré : le composer est à moins d'un écran du haut de page.
    haut = page.evaluate_script(
      "document.querySelector('[data-testid=\"meeting-actions-add-toggle\"]').getBoundingClientRect().top + window.scrollY"
    ).to_f
    assert haut < 900, "le composer d'action doit être atteignable en un défilement court — mesuré à #{haut.round} px"

    # Et aucun débordement horizontal : la colonne principale tient dans la page.
    debordement = page.evaluate_script(
      "document.documentElement.scrollWidth - document.documentElement.clientWidth"
    ).to_i
    assert debordement <= 0, "aucun défilement horizontal attendu — mesuré #{debordement} px"

    # ISC-1444 (2026-09-21) — la sidebar n'existe plus : la colonne de droite
    # est la note du point en cours, la présence est sous le titre, et la
    # logistique est passée sous la grille.
    assert_no_selector "[data-testid=meeting-sidebar]"
    assert_selector "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel]"
    assert_selector "[data-testid=meeting-notes-column] [data-testid=meeting-participants]"
    assert_selector "[data-testid=meeting-below-fold] [data-testid=event-details]"
    screenshot_fullpage("reunions-1167-pendant-actions-au-centre")
  end

  test "le parcours d'une réunion : créer, détailler, ranger, supprimer" do
    @entry.start_meeting!(@orga)
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-actions-panel]", wait: ATTENTE_SERVEUR

    # ── ISC-1053 : l'action naît to-do ────────────────────────────────────────
    wait_for_stimulus("disclosure")
    js_click "[data-testid=meeting-actions-add-toggle]"
    assert_selector "[data-testid=meeting-action-body-field]", wait: ATTENTE_SERVEUR
    js_fill "meeting_action[body]", "Demander un second devis d'irrigation"
    js_submit "[data-testid=meeting-action-submit]"
    assert_selector "[data-testid=meeting-action-body]", text: "Demander un second devis d'irrigation",
                    wait: ATTENTE_SERVEUR

    action = @entry.meeting_actions.find_by!(body: "Demander un second devis d'irrigation")
    assert_eventually(true) { action.reload.promoted? }
    # La pilule dit OÙ vit la tâche — pas « to-do créé ».
    assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-todo-link]",
                    text: /Coordination · Weekly Academy/, wait: ATTENTE_SERVEUR
    screenshot_fullpage("reunions-1167-ligne-avec-ses-gestes")

    # ── ISC-1056 : la modale de détail, description et sous-tâches ────────────
    wait_for_stimulus("meeting-actions")
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-body]"
    assert_selector "dialog[data-testid=meeting-action-detail-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-action-subtasks-empty]", text: "Aucune sous-tâche."
    js_fill "title", "Appeler le fournisseur"
    js_submit "[data-testid=meeting-action-subtask-submit]"
    assert_selector "[data-testid=meeting-action-subtask]", text: "Appeler le fournisseur", wait: ATTENTE_SERVEUR
    assert_eventually(1) { action.reload.todo_recording.children.where(recordable_type: "Todo").count }
    screenshot_responsive("reunions-1167-modale-detail")

    # ── ISC-1055 : ranger la tâche dans un autre projet ───────────────────────
    js_click "[data-testid=meeting-action-detail-ranger]"
    assert_selector "dialog[data-testid=meeting-actions-promote-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=promote-current-location]", text: /Coordination · Weekly Academy/
    screenshot_responsive("reunions-1167-modale-ranger")
    page.execute_script(
      "const s = document.querySelector('[data-testid=\"promote-project\"]'); " \
      "s.value = arguments[0]; s.dispatchEvent(new Event('change', {bubbles: true}))", @liste.id.to_s
    )
    js_submit "[data-testid=promote-submit]"
    assert_no_selector "dialog[data-testid=meeting-actions-promote-modal]", wait: ATTENTE_SERVEUR
    assert_eventually(@cible.id) { action.reload.todo_recording.reload.bucket_id }
    assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-todo-link]",
                    text: /Pépinière-école · Aménagements/, wait: ATTENTE_SERVEUR
    # La sous-tâche a suivi — sinon elle resterait visible dans l'ancien projet.
    sous = action.todo_recording.children.where(recordable_type: "Todo").first
    assert_equal @cible.id, sous.reload.bucket_id

    # ── ISC-1057 : supprimer, avec une confirmation qui NOMME ─────────────────
    # Le survol RÉVÈLE les deux icônes sur desktop (`lg:opacity-0` +
    # `lg:group-hover:opacity-100`) — et c'est une preuve, pas une commodité :
    # Selenium tient un élément d'opacité nulle pour NON affiché, donc si le
    # `find` qui suit réussit, c'est que le survol a bien fait son travail.
    find("#row_meeting_action_#{action.id}").hover
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-delete]"
    assert_selector "dialog[data-testid=meeting-action-delete-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-action-delete-todo]",
                    text: /La tâche créée dans Pépinière-école · Aménagements sera mise à la corbeille\./
    screenshot_responsive("reunions-1167-modale-suppression")
    js_click "[data-testid=meeting-action-delete-confirm]"
    assert_no_selector "#row_meeting_action_#{action.id}", wait: ATTENTE_SERVEUR
    assert_eventually("trashed") { action.todo_recording.reload.status }
  end

  test "ISC-1058 — l'avertissement d'accès se voit sur la ligne, et le lien d'invitation est réservé" do
    dehors = User.create!(email_address: "dehors@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: dehors, hub: @hub, role: "member")
    ferme, liste_fermee = projet_avec_todos("Comité restreint", access: "invite_only")
    ferme.project_memberships.create!(user: @orga)
    @entry.start_meeting!(@orga)

    Current.user = @orga
    action = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @orga, owner: dehors)
    action.reparent_todo!(by: @orga, todolist_recording_id: liste_fermee.id)
    Current.user = nil

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "#row_meeting_action_#{action.id} [data-testid=meeting-action-assignee-noaccess]",
                    text: /Zoé n'a pas accès à Comité restreint/, wait: ATTENTE_SERVEUR
    screenshot_responsive("reunions-1167-avertissement-acces")

    # L'admin du hub, lui, se voit offrir la porte d'invitation.
    wait_for_stimulus("meeting-actions")
    js_click "#row_meeting_action_#{action.id} [data-testid=meeting-action-body]"
    assert_selector "dialog[data-testid=meeting-action-detail-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-action-invite]", text: "Inviter au projet"
  end
end
