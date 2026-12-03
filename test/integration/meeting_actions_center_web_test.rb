require "test_helper"

# ISC-1052/1056/1057/1058 (#1167) — LES ACTIONS AU CENTRE DE LA PAGE, par l'ÉCRAN.
#
# Retour d'usage du 2026-09-09 (première réunion Semisto menée de bout en bout
# dans Terranova) : « ça marche très bien », et deux limites mesurées à l'usage —
# le relevé était dans la marge alors qu'il est l'objet de la séance, et la
# suppression d'une action était introuvable.
#
# Le décor : le projet de la réunion a un outil To-dos, donc chaque action naît
# avec sa tâche (ISC-1053). C'est ce qui rend vérifiables la pilule
# « Projet · Liste », la phrase de confirmation et l'avertissement d'accès.
class MeetingActionsCenterWebTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)      # admin du hub
    @lecteur = users(:two)   # membre simple
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 9, 9, 30),
                                    ends_at: Time.zone.local(2026, 9, 9, 12, 0)),
      title: "Weekly Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def creer!(attrs = {})
    Current.user = @orga
    action = @entry.meeting_actions.create!({ body: "Demander un second devis", created_by: @orga }.merge(attrs))
    Current.user = nil
    action
  end

  def projet_cible(name: "Pépinière-école", access: "all_access", membres: [])
    projet = Project.create!(hub: @hub, name: name, kind: "circle", creator: @orga, access: access)
    membres.each { |u| projet.project_memberships.create!(user: u) }
    todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
    liste = Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ projet, liste ]
  end

  # ── ISC-1052 — la place du relevé ──────────────────────────────────────────

  test "pendant : le relevé est dans la colonne de droite, sous la note du point en cours" do
    @entry.start_meeting!(@orga)
    creer!

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_response :success

    # Retour Michael (2026-10-26) : le relevé quitte la colonne principale pour
    # la colonne de droite ; « Qui est là » prend sa place sous l'ODJ.
    assert_select "[data-testid=meeting-columns] > div.lg\\:col-span-3 [data-testid=meeting-actions-slot]", count: 0
    assert_select "[data-testid=meeting-notes-column] [data-testid=meeting-actions-slot]"
    assert_select "[data-testid=meeting-columns] > div.lg\\:col-span-3 [data-testid=meeting-participants]"

    # L'ordre de lecture : ODJ, présence, note du point, actions, puis notes.
    corps = response.body
    odj = corps.index('data-testid="agenda-section"')
    presence = corps.index('data-testid="meeting-participants"')
    panneau = corps.index('data-testid="agenda-note-panel"')
    actions = corps.index('data-testid="meeting-actions-slot"')
    notes = corps.index('data-testid="meeting-notes"')
    assert odj < presence, "l'ordre du jour se lit AVANT « Qui est là »"
    assert panneau < actions, "la note du point en cours se lit AVANT le relevé d'actions"
    assert actions < notes, "le relevé d'actions se lit AVANT les notes de séance (sous la grille depuis ISC-1444)"

    # ISC-1444 (2026-09-21) — la sidebar n'existe plus : présence sous le titre,
    # colonne de droite = note du point en cours, logistique sous la grille.
    assert_select "[data-testid=meeting-sidebar]", count: 0
    assert_select "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel]"
    assert_select "[data-testid=meeting-below-fold] [data-testid=event-details]"
  end

  test "hors réunion, la disposition d'origine ne bouge pas" do
    creer!

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_response :success

    assert_select "[data-testid=meeting-columns]", { count: 0 }, "pas de grille hors réunion"
    assert_select "[data-testid=meeting-actions-slot]", count: 0
    assert_select "[data-testid=meeting-actions-quiet]"
  end

  # ── ISC-1057 — deux icônes, et une confirmation qui nomme ──────────────────

  test "chaque ligne porte une icône d'édition et une icône de suppression" do
    @entry.start_meeting!(@orga)
    action = creer!

    connecter @lecteur
    get schedule_entry_path(@recording)

    assert_select "#row_meeting_action_#{action.id}" do
      assert_select "[data-testid=meeting-action-edit][aria-label=?]", "Modifier cette tâche"
      assert_select "[data-testid=meeting-action-delete][aria-label=?]", "Supprimer cette tâche"
    end
    # Le lien TEXTE « Modifier » a disparu au profit de l'icône.
    assert_select "#row_meeting_action_#{action.id} a", text: "Modifier", count: 0
  end

  test "la modale de confirmation nomme l'action ET la tâche emportée" do
    action = creer!

    connecter @lecteur
    get deletion_schedule_entry_meeting_action_path(@recording, action)
    assert_response :success

    assert_select "[data-testid=meeting-action-delete-modal]" do
      assert_select "h3", text: "Supprimer cette tâche ?"
      assert_select "[data-testid=meeting-action-delete-body]", text: "Demander un second devis"
      assert_select "[data-testid=meeting-action-delete-todo]",
                    text: /La tâche créée dans Coordination · Weekly Academy du 9 septembre 2026 sera mise à la corbeille\./
      assert_select "[data-testid=meeting-action-delete-confirm]"
    end
  end

  test "confirmer supprime la ligne ET met sa tâche à la corbeille" do
    action = creer!
    todo_recording = action.todo_recording

    connecter @lecteur
    assert_difference -> { MeetingAction.count }, -1 do
      delete schedule_entry_meeting_action_path(@recording, action), as: :turbo_stream
    end
    assert_response :success
    assert_equal "trashed", todo_recording.reload.status
  end

  # ── ISC-1055/1056 — la modale de détail ────────────────────────────────────

  test "la modale de détail porte la description, les sous-tâches et le rangement" do
    action = creer!

    connecter @lecteur
    get detail_schedule_entry_meeting_action_path(@recording, action)
    assert_response :success

    assert_select "[data-testid=meeting-action-detail-modal]" do
      assert_select "[data-testid=meeting-action-detail-body]", text: "Demander un second devis"
      assert_select "[data-testid=meeting-action-detail-location]",
                    text: "Coordination · Weekly Academy du 9 septembre 2026"
      assert_select "[data-testid=meeting-action-description]"
      assert_select "[data-testid=meeting-action-subtasks-empty]", text: "Aucune sous-tâche."
      assert_select "[data-testid=meeting-action-subtask-form]"
      assert_select "[data-testid=meeting-action-detail-ranger]", text: "Ranger la tâche"
    end
  end

  test "une sous-tâche s'ajoute et se coche depuis la modale, par la spine" do
    action = creer!

    connecter @lecteur
    assert_difference -> { Todo.count }, 1 do
      post subtasks_schedule_entry_meeting_action_path(@recording, action),
           params: { title: "Appeler le fournisseur" }
    end
    assert_response :success
    assert_select "[data-testid=meeting-action-subtask]", text: "Appeler le fournisseur"

    sous = action.todo_recording.children.where(recordable_type: "Todo").first
    assert_equal action.todo_recording.bucket_id, sous.bucket_id

    patch subtask_schedule_entry_meeting_action_path(@recording, action, subtask_id: sous.id)
    assert_response :success
    assert sous.recordable.reload.completed?, "Todo#complete! — la porte du modèle"

    patch subtask_schedule_entry_meeting_action_path(@recording, action, subtask_id: sous.id)
    assert_not sous.recordable.reload.completed?, "re-cocher rouvre"
  end

  test "la description s'écrit dans les notes de la tâche, sous le paragraphe d'origine" do
    action = creer!

    connecter @lecteur
    patch description_schedule_entry_meeting_action_path(@recording, action),
          params: { description: "<p>Deux devis minimum.</p>" }
    assert_response :no_content

    html = action.todo_recording.recordable.reload.notes.body.to_html
    assert html.strip.start_with?("<p>Relevée en réunion"), "le lien retour reste en tête"
    assert_includes html, "Deux devis minimum."
  end

  test "ranger depuis la modale déplace la tâche, sans en créer une seconde" do
    cible, liste = projet_cible
    action = creer!

    connecter @lecteur
    assert_no_difference -> { Todo.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: liste.id }, as: :turbo_stream
    end
    assert_response :success
    assert_equal cible.id, action.todo_recording.reload.bucket_id
    assert_equal liste.id, action.todo_recording.parent_id
  end

  # ── ISC-1058 — assigner à quiconque du hub, et le dire ─────────────────────

  test "le sélecteur de porteur offre les humains du hub, pas les seuls membres du projet" do
    dehors = User.create!(email_address: "dehors@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: dehors, hub: @hub, role: "member")
    @entry.start_meeting!(@orga)

    connecter @lecteur
    get schedule_entry_path(@recording)

    # Une personne du hub HORS projet doit pouvoir porter une action.
    assert_select "[data-testid=meeting-action-owner-field] option[value=?]", dehors.id.to_s
  end

  test "l'avertissement d'accès apparaît pour un assigné hors projet, et disparaît une fois membre" do
    ferme, liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga, @lecteur ])
    dehors = User.create!(email_address: "dehors2@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: dehors, hub: @hub, role: "member")
    action = creer!(owner: dehors)
    Current.user = @orga
    action.reparent_todo!(by: @orga, todolist_recording_id: liste_fermee.id)
    Current.user = nil

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "#row_meeting_action_#{action.id} [data-testid=meeting-action-assignee-noaccess]",
                  text: /Zoé n'a pas accès à Comité restreint : il ne verra pas cette tâche\./

    ferme.project_memberships.create!(user: dehors)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-action-assignee-noaccess]", { count: 0 },
      "la personne entrée dans le projet éteint l'avertissement, sans autre geste"
  end

  test "le lien « Inviter au projet » n'est offert qu'à qui peut inviter" do
    _ferme, liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga, @lecteur ])
    dehors = User.create!(email_address: "dehors3@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: dehors, hub: @hub, role: "member")
    action = creer!(owner: dehors)
    Current.user = @orga
    action.reparent_todo!(by: @orga, todolist_recording_id: liste_fermee.id)
    Current.user = nil

    connecter @lecteur   # membre simple : il voit l'avertissement, pas le lien
    get detail_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=meeting-action-assignee-noaccess]"
    assert_select "[data-testid=meeting-action-invite]", count: 0

    delete session_path
    connecter @orga      # admin du hub : lui peut inviter
    get detail_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=meeting-action-invite]", text: "Inviter au projet"
  end
end
