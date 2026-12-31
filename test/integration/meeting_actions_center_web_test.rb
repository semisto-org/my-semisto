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
    @organizer = users(:one)      # admin du hub
    @lecteur = users(:two)   # membre simple
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 9, 9, 30),
                                    ends_at: Time.zone.local(2026, 9, 9, 12, 0)),
      title: "Weekly Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def creer!(attrs = {})
    Current.user = @organizer
    action = @entry.meeting_actions.create!({ body: "Demander un second devis", created_by: @organizer }.merge(attrs))
    Current.user = nil
    action
  end

  def target_project(name: "Pépinière-école", access: "all_access", membres: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    membres.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  # ── ISC-1052 — la place du relevé ──────────────────────────────────────────

  # ── ISC-1057 — deux icônes, et une confirmation qui nomme ──────────────────

  test "la modale de confirmation nomme l'action ET la tâche emportée" do
    action = creer!

    sign_in @lecteur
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

    sign_in @lecteur
    assert_difference -> { MeetingAction.count }, -1 do
      delete schedule_entry_meeting_action_path(@recording, action), as: :turbo_stream
    end
    assert_response :success
    assert_equal "trashed", todo_recording.reload.status
  end

  # ── ISC-1055/1056 — la modale de détail ────────────────────────────────────

  test "la modale de détail porte la description, les sous-tâches et le rangement" do
    action = creer!

    sign_in @lecteur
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

    sign_in @lecteur
    assert_difference -> { Todo.count }, 1 do
      post subtasks_schedule_entry_meeting_action_path(@recording, action),
           params: { title: "Appeler le fournisseur" }
    end
    assert_response :success
    assert_select "[data-testid=meeting-action-subtask]", text: "Appeler le fournisseur"

    under = action.todo_recording.children.where(recordable_type: "Todo").first
    assert_equal action.todo_recording.bucket_id, under.bucket_id

    patch subtask_schedule_entry_meeting_action_path(@recording, action, subtask_id: under.id)
    assert_response :success
    assert under.recordable.reload.completed?, "Todo#complete! — la porte du modèle"

    patch subtask_schedule_entry_meeting_action_path(@recording, action, subtask_id: under.id)
    assert_not under.recordable.reload.completed?, "re-cocher rouvre"
  end

  test "la description s'écrit dans les notes de la tâche, sous le paragraphe d'origine" do
    action = creer!

    sign_in @lecteur
    patch description_schedule_entry_meeting_action_path(@recording, action),
          params: { description: "<p>Deux devis minimum.</p>" }
    assert_response :no_content

    html = action.todo_recording.recordable.reload.notes.body.to_html
    assert html.strip.start_with?("<p>Relevée en réunion"), "le lien retour reste en tête"
    assert_includes html, "Deux devis minimum."
  end

  test "ranger depuis la modale déplace la tâche, sans en créer une seconde" do
    target, list = target_project
    action = creer!

    sign_in @lecteur
    assert_no_difference -> { Todo.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: list.id }, as: :turbo_stream
    end
    assert_response :success
    assert_equal target.id, action.todo_recording.reload.bucket_id
    assert_equal list.id, action.todo_recording.parent_id
  end

  # ── ISC-1058 — assigner à quiconque du hub, et le dire ─────────────────────

  test "le lien « Inviter au projet » n'est offert qu'à qui peut inviter" do
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer, @lecteur ])
    outside = User.create!(email_address: "dehors3@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: outside, hub: @hub, role: "member")
    action = creer!(owner: outside)
    Current.user = @organizer
    action.reparent_todo!(by: @organizer, todolist_recording_id: closed_list.id)
    Current.user = nil

    sign_in @lecteur   # membre simple : il voit l'avertissement, pas le lien
    get detail_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=meeting-action-assignee-noaccess]"
    assert_select "[data-testid=meeting-action-invite]", count: 0

    delete session_path
    sign_in @organizer      # admin du hub : lui peut inviter
    get detail_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=meeting-action-invite]", text: "Inviter au projet"
  end
end
