require "test_helper"

# T5 Réunions (ISC-813/814/822) — le relevé d'actions PAR L'API : CRUD, « réglé
# en séance » et PROMOTION via le recording de l'événement (patron AgendaItem).
#
# Le contraste avec l'ODJ est LE point du test : ici la garde organisateurs
# n'existe pas (D2) — un simple membre du projet écrit —, mais la PROMOTION,
# elle, reste bornée AU MODÈLE aux projets accessibles au porteur du jeton :
# un `todolist_recording_id` forgé vers un projet fermé repart en 403
# `project_off_limits`, une action déjà promue en 409, un projet sans liste en
# 422. L'API traduit les refus du modèle, elle ne les contourne pas.
class ApiMeetingActionsTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)   # membre simple — c'est LUI qui borne les tests
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @auth_organizer = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: "cli-orga").raw_token}" }
    @auth_reader = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: "cli-lecteur").raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}/meeting_actions"

  def target_project(name: "Pépinière-école", access: "all_access", membres: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    membres.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  def creer!(attrs = {})
    Current.user = @organizer
    action = @entry.meeting_actions.create!({ body: "Demander un second devis", created_by: @organizer }.merge(attrs))
    Current.user = nil
    action
  end

  # ── CRUD ouvert (D2) ────────────────────────────────────────────────────────

  test "un simple membre relève, lit, édite et supprime ses actions par l'API (D2)" do
    post base, headers: @auth_reader, params: { body: "Demander un second devis", owner_id: @organizer.id }
    assert_response :created
    action = JSON.parse(response.body)["meeting_action"]
    assert_equal "Demander un second devis", action["body"]
    assert_equal @organizer.id, action["owner_id"]
    assert_equal @lecteur.id, action["created_by_id"], "l'auteur est le PORTEUR DU JETON"
    assert_nil action["done_inline_at"]
    assert_nil action["todo_recording_id"]

    post base, headers: @auth_reader, params: { body: "Recompter la caisse du bar" }
    assert_response :created
    second = JSON.parse(response.body)["meeting_action"]
    assert_equal 1, second["position"], "l'ajout se fait EN QUEUE, jamais en tête"

    get base, headers: @auth_organizer
    assert_response :success
    assert_equal [ "Demander un second devis", "Recompter la caisse du bar" ],
                 JSON.parse(response.body)["meeting_actions"].map { |a| a["body"] }

    patch "#{base}/#{action["id"]}", headers: @auth_reader, params: { body: "Demander DEUX devis", owner_id: "" }
    assert_response :success
    assert_equal "Demander DEUX devis", JSON.parse(response.body)["meeting_action"]["body"]
    assert_nil MeetingAction.find(action["id"]).owner_id

    delete "#{base}/#{second["id"]}", headers: @auth_reader
    assert_response :no_content
    assert_not MeetingAction.exists?(second["id"])
  end

  test "les invariants du modèle passent par l'API : texte requis, porteur du hub" do
    post base, headers: @auth_reader, params: { body: "" }
    assert_response :unprocessable_content

    foreign = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    post base, headers: @auth_reader, params: { body: "Action forgée", owner_id: foreign.id }
    assert_response :unprocessable_content
    assert_equal 0, @entry.meeting_actions.count
  end

  test "2026-11-11 — project_id : la tâche naît dans les « Tâches libres » du projet ; hors accès, 422" do
    project, _list = target_project(membres: [ @lecteur ])
    post base, params: { body: "Commander les tuteurs", project_id: project.id }, headers: @auth_reader, as: :json
    assert_response :created
    todo = Recording.find(response.parsed_body["todo_recording_id"])
    assert_equal project, todo.bucket
    assert todo.parent.recordable.loose

    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @organizer, access: "invite_only")
    closed.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    post base, params: { body: "Forgé", project_id: closed.id }, headers: @auth_reader, as: :json
    assert_response :unprocessable_content
  end

  test "réglé en séance : POST coche, DELETE décoche, et c'est idempotent" do
    action = creer!

    post "#{base}/#{action.id}/done_inline", headers: @auth_reader
    assert_response :success
    set = JSON.parse(response.body)["meeting_action"]["done_inline_at"]
    assert_not_nil set

    post "#{base}/#{action.id}/done_inline", headers: @auth_reader
    assert_response :success
    assert_equal set, JSON.parse(response.body)["meeting_action"]["done_inline_at"],
                 "re-cocher ne rajeunit pas l'horodatage"

    delete "#{base}/#{action.id}/done_inline", headers: @auth_reader
    assert_response :success
    assert_nil JSON.parse(response.body)["meeting_action"]["done_inline_at"]
  end

  # ── La promotion (ISC-814) ──────────────────────────────────────────────────

  test "promote crée un VRAI to-do de la spine, lié dans les deux sens" do
    target, list = target_project
    action = creer!(owner: @lecteur)

    assert_difference -> { Todo.count } => 1 do
      post "#{base}/#{action.id}/promote", headers: @auth_reader,
           params: { todolist_recording_id: list.id, assignee_id: @lecteur.id, due_on: "2026-10-15" }
    end
    assert_response :created
    body = JSON.parse(response.body)
    todo_recording = Recording.find(body["todo_recording_id"])
    assert_equal body["todo_recording_id"], body["meeting_action"]["todo_recording_id"], "le lien aller"
    assert_equal target, todo_recording.bucket
    assert_equal list, todo_recording.parent
    assert_equal "Demander un second devis", todo_recording.title
    assert_equal Date.new(2026, 10, 15), todo_recording.recordable.due_on
    assert_equal [ @lecteur.id ], todo_recording.recordable.assignee_ids
    assert_includes todo_recording.recordable.notes.body.to_html, schedule_entry_path(@recording),
                    "le to-do garde la trace de sa réunion d'origine (lien retour)"
  end

  test "sans date, l'échéance du to-do né reste VIDE — jamais inventée" do
    _target, list = target_project
    action = creer!

    post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :created
    assert_nil Recording.find(JSON.parse(response.body)["todo_recording_id"]).recordable.due_on
  end

  test "un project_id seul suffit : la première liste du projet accueille le to-do" do
    target, list = target_project
    action = creer!

    post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { project_id: target.id }
    assert_response :created
    assert_equal list, Recording.find(JSON.parse(response.body)["todo_recording_id"]).parent
  end

  # ── Les trois refus nommés ──────────────────────────────────────────────────

  test "un projet hors des accès du porteur du jeton est un 403 project_off_limits" do
    closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    action = creer!

    assert_no_difference -> { Todo.count } do
      post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { todolist_recording_id: closed_list.id }
    end
    assert_response :forbidden
    assert_equal "project_off_limits", JSON.parse(response.body).dig("error", "code")

    assert_no_difference -> { Todo.count } do
      post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { project_id: closed.id }
    end
    assert_response :forbidden
    assert_not action.reload.promoted?

    # L'organisateur, lui, y a accès : la borne suit LE PORTEUR, pas le rôle.
    post "#{base}/#{action.id}/promote", headers: @auth_organizer, params: { todolist_recording_id: closed_list.id }
    assert_response :created
  end

  test "une action déjà promue est un 409 already_promoted" do
    _target, list = target_project
    action = creer!
    post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :created

    assert_no_difference -> { Todo.count } do
      post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { todolist_recording_id: list.id }
    end
    assert_response :conflict
    assert_equal "already_promoted", JSON.parse(response.body).dig("error", "code")
  end

  test "un projet sans outil to-dos est un 422 no_todolist" do
    without = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @organizer, access: "all_access")
    action = creer!

    post "#{base}/#{action.id}/promote", headers: @auth_reader, params: { project_id: without.id }
    assert_response :unprocessable_content
    assert_equal "no_todolist", JSON.parse(response.body).dig("error", "code")
  end

  # ── Isolation et live ───────────────────────────────────────────────────────

  test "isolation : un recording d'un autre type, ou hors portée, est un 404" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @organizer).root_recording
    get "/api/v1/recordings/#{board.id}/meeting_actions", headers: @auth_organizer
    assert_response :not_found

    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @organizer, access: "invite_only")
    closed.project_memberships.create!(user: @organizer)
    schedule = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    hidden = Recording.compose!(bucket: closed, creator: @organizer, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 3.days.from_now), title: "Réunion fermée")

    post "/api/v1/recordings/#{hidden.id}/meeting_actions", headers: @auth_reader, params: { body: "Forgée" }
    assert_response :not_found
  end

  test "les mutations par l'API diffusent aussi le panneau (D6)" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :actions ])
    diffusions = capture_broadcasts(stream) do
      post base, headers: @auth_reader, params: { body: "Depuis le CLI" }
    end
    assert_equal 1, diffusions.size
  end
end
