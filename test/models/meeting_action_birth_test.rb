require "test_helper"

# ISC-1053→1058 (#1167) — UNE ACTION NAÎT TO-DO, au MODÈLE.
#
# Le renversement du 2026-09-09 : la promotion n'est plus un geste de tri
# d'après-réunion, c'est la naissance. Ce fichier prouve les cinq faits sur
# lesquels tout le reste s'appuie — la liste de réunion composée à la volée et
# réutilisée, la tâche née dans la même transaction, le rangement qui déplace
# (sous-tâches comprises) au lieu de recréer, la corbeille qui suit la ligne, et
# l'avertissement d'accès qui ne bloque rien.
#
# Il vit à côté de `meeting_action_test.rb` (la tranche T5) plutôt que dedans :
# ce dernier décrit le modèle SANS outil To-dos dans le projet de la réunion,
# décor qu'il faudrait défaire pour tester la naissance.
class MeetingActionBirthTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)      # admin du hub — voit tout
    @lecteur = users(:two)   # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    # LE décor de cette tranche : le projet de la réunion a un outil To-dos.
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 9, 9, 30),
                                    ends_at: Time.zone.local(2026, 9, 9, 12, 0)),
      title: "Weekly Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  def creer!(attrs = {})
    @entry.meeting_actions.create!({ body: "Demander un second devis", created_by: @lecteur }.merge(attrs))
  end

  def target_project(name: "Pépinière-école", access: "all_access", membres: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    membres.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  # ── ISC-1054 — la liste de réunion ─────────────────────────────────────────

  test "meeting_todolist! compose « Titre — date » dans le projet de la réunion, et la réutilise" do
    list = @entry.meeting_todolist!(creator: @organizer)

    assert_equal "Todolist", list.recordable_type
    assert_equal "Weekly Academy du 9 septembre 2026", list.title
    assert_equal @project, list.bucket
    assert_equal @todoset, list.parent
    assert_equal @entry.id, list.recordable.schedule_entry_id
    assert_not list.recordable.loose, "c'est une liste ORDINAIRE, pas la liste système"

    # Idempotent : un second appel ne compose pas une seconde liste.
    assert_no_difference -> { Todolist.count } do
      assert_equal list.id, @entry.meeting_todolist!(creator: @lecteur).id
    end
  end

  test "une liste d'avant décembre 2026, titrée avec un tiret cadratin, est adoptée et pas doublée" do
    former = Recording.compose!(bucket: @project, creator: @organizer, parent: @todoset, recordable: Todolist.new,
                                  title: "Weekly Academy \u2014 9 septembre 2026")

    assert_no_difference -> { Todolist.count } do
      assert_equal former.id, @entry.meeting_todolist!(creator: @organizer).id
    end
    assert_equal @entry.id, former.recordable.reload.schedule_entry_id
  end

  test "la liste de réunion reste offerte par without_loose_todolist (liste ordinaire)" do
    list = @entry.meeting_todolist!(creator: @organizer)
    offered = Recording.active.where(recordable_type: "Todolist", bucket_id: @project.id).without_loose_todolist
    assert_includes offered.map(&:id), list.id
  end

  test "renommer la liste à la main ne la perd pas — la colonne fait foi" do
    list = @entry.meeting_todolist!(creator: @organizer)
    list.update!(title: "Les trucs du mercredi")

    assert_equal list.id, @entry.meeting_todolist!(creator: @organizer).id
  end

  test "une liste écrite à la main sous le bon titre est ADOPTÉE, jamais doublée" do
    house = Recording.compose!(bucket: @project, creator: @organizer, parent: @todoset,
                                recordable: Todolist.new, title: @entry.meeting_todolist_title)

    assert_no_difference -> { Todolist.count } do
      assert_equal house.id, @entry.meeting_todolist!(creator: @organizer).id
    end
    assert_equal @entry.id, house.recordable.reload.schedule_entry_id
  end

  test "un projet sans outil To-dos est un refus NOMMÉ" do
    bare = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @organizer)
    calendar = bare.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: bare, creator: @organizer, parent: calendar,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")

    assert_raises(MeetingAction::NoTodolist) { rec.recordable.meeting_todolist!(creator: @organizer) }
  end

  # ── ISC-1053 — la naissance ────────────────────────────────────────────────

  test "créer une action compose un VRAI to-do dans la liste de la réunion" do
    action = nil
    assert_difference -> { Todo.count } => 1, -> { Todolist.count } => 1 do
      action = creer!(owner: @organizer)
    end

    assert action.promoted?, "promoted? est vrai dès la naissance"
    todo_rec = action.todo_recording
    assert_equal "Todo", todo_rec.recordable_type
    assert_equal @project, todo_rec.bucket
    assert_equal "Weekly Academy du 9 septembre 2026", todo_rec.parent.title
    assert_equal action.body, todo_rec.title
    assert_equal [ @organizer.id ], todo_rec.recordable.assignee_ids, "le porteur devient l'assigné"
    assert_includes todo_rec.recordable.notes.body.to_html,
      Rails.application.routes.url_helpers.schedule_entry_path(@recording),
      "le lien retour vers la réunion est écrit dans les notes"
    assert todo_rec.events.exists?(action: "created"), "la tâche née est journalisée comme une vraie"
  end

  test "la deuxième action de la même réunion RÉUTILISE la liste" do
    one = creer!
    two = creer!(body: "Recompter la caisse")

    assert_difference -> { Todolist.count } => 0 do
      creer!(body: "Troisième")
    end
    assert_equal one.todo_recording.parent_id, two.todo_recording.parent_id
  end

  test "un projet de réunion SANS todoset crée l'action quand même, sans tâche" do
    bare = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @organizer)
    calendar = bare.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: bare, creator: @organizer, parent: calendar,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")

    action = nil
    assert_no_difference -> { Todo.count } do
      action = rec.recordable.meeting_actions.create!(body: "Noter quand même", created_by: @organizer)
    end
    assert action.persisted?, "une réunion ne s'arrête pas parce qu'un projet est mal outillé"
    assert_not action.promoted?
  end

  # Renversé le 2026-12-24 (Michael) : une tâche gardée de réunion en réunion
  # apparaissait en double dans « Mes tâches ».
  test "une action REPRISE porte la MÊME tâche, passée dans la liste de la nouvelle réunion" do
    type = @hub.meeting_types.create!(name: "Weekly Academy")
    @entry.assign_meeting_type!(id: type.id)
    next_rec = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 16, 9, 30)), title: "Weekly Academy")
    following = next_rec.recordable
    following.assign_meeting_type!(id: type.id)

    source = creer!(owner: @organizer)
    resumption = nil
    assert_no_difference -> { Todo.count } do
      resumption = source.carry_forward!(to: following, by: @organizer)
    end

    assert_equal source.id, resumption.carried_from_id, "la provenance est intacte"
    assert resumption.promoted?
    assert_equal source.todo_recording_id, resumption.todo_recording_id
    assert_equal "Weekly Academy du 16 septembre 2026", resumption.todo_recording.reload.parent.title
    assert_equal [ @organizer.id ], resumption.assignee_ids

    resumption.destroy!
    assert_equal "active", source.todo_recording.reload.status, "la réunion d'avant suit encore cette tâche"
  end

  # ── ISC-1055 — ranger la tâche ─────────────────────────────────────────────

  test "reparent_todo! déplace la tâche ET ses sous-tâches, et journalise" do
    target, list = target_project
    action = creer!
    todo_rec = action.todo_recording
    under = Recording.compose!(bucket: todo_rec.bucket, creator: @organizer, parent: todo_rec,
                              recordable: Todo.new, title: "Appeler le fournisseur")

    assert_no_difference -> { Todo.count } do
      action.reparent_todo!(by: @lecteur, todolist_recording_id: list.id)
    end

    todo_rec.reload
    assert_equal list, todo_rec.parent
    assert_equal target, todo_rec.bucket
    assert_equal target.id, under.reload.bucket_id, "la descendance suit — sinon elle reste visible dans l'ancien projet"
    assert_equal todo_rec.id, under.parent_id, "elle reste une SOUS-tâche"
    assert todo_rec.events.exists?(action: "moved")
    assert_equal todo_rec.id, action.reload.todo_recording_id, "la même tâche, rangée ailleurs"
  end

  test "reparent_todo! refuse un projet hors des accès du déplaceur" do
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    action = creer!
    before = action.todo_recording.parent_id

    assert_raises(MeetingAction::ProjectOffLimits) do
      action.reparent_todo!(by: @lecteur, todolist_recording_id: closed_list.id)
    end
    assert_equal before, action.todo_recording.reload.parent_id, "rien n'a bougé"
  end

  test "reparent_todo! vers un projet sans liste est un refus nommé" do
    without = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @organizer, access: "all_access")
    action = creer!

    assert_raises(MeetingAction::NoTodolist) { action.reparent_todo!(by: @lecteur, project_id: without.id) }
  end

  test "reparent_todo! sans tâche est un refus nommé" do
    bare = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @organizer)
    calendar = bare.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: bare, creator: @organizer, parent: calendar,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")
    action = rec.recordable.meeting_actions.create!(body: "Sans tâche", created_by: @organizer)
    _target, list = target_project

    assert_raises(MeetingAction::NoTodo) { action.reparent_todo!(by: @organizer, todolist_recording_id: list.id) }
  end

  # ── ISC-1057 — la tâche suit sa ligne à la corbeille ───────────────────────

  test "supprimer l'action met sa tâche à la corbeille — pas à la poubelle" do
    action = creer!
    todo_rec = action.todo_recording

    action.destroy!

    assert_equal "trashed", todo_rec.reload.status
    assert Todo.exists?(todo_rec.recordable_id), "la tâche existe toujours : elle se restaure"
  end

  # ── ISC-1056 — la description, et le paragraphe qu'on ne perd pas ──────────

  test "la description s'écrit sous le paragraphe d'origine, qui reste en tête" do
    action = creer!
    todo = action.todo_recording.recordable

    todo.update!(notes: action.notes_with_origin("<p>Deux devis minimum.</p>"))

    html = todo.reload.notes.body.to_html
    assert html.strip.start_with?("<p>Relevée en réunion"), "le lien retour reste en tête"
    assert_includes html, "Deux devis minimum."
    assert_equal 1, html.scan("Relevée en réunion").size, "un seul paragraphe d'origine"
    assert_equal "<p>Deux devis minimum.</p>", action.todo_description_html.strip,
      "ce que l'écran édite, c'est la description SEULE"

    # Idempotent : réenregistrer n'empile pas un second paragraphe d'origine.
    todo.update!(notes: action.notes_with_origin(action.todo_description_html))
    assert_equal 1, todo.reload.notes.body.to_html.scan("Relevée en réunion").size
  end

  # ── ISC-1058 — assigner à quiconque du hub, et le dire quand ça coince ─────

  test "le sélecteur de porteur offre TOUS les humains du hub, pas les seuls membres du projet" do
    outside = User.create!(email_address: "dehors@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: outside, hub: @hub, role: "member")

    assert_includes @entry.designatable_people.map(&:id), outside.id
    assert_not_includes @project.members.map(&:id), outside.id, "elle n'est pas membre du projet — et c'est le point"
  end

  test "l'avertissement d'accès est un SIGNAL, pas une garde" do
    closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer, @lecteur ])
    outside = User.create!(email_address: "dehors2@example.com", password: "password", full_name: "Zoé Dehors")
    Membership.create!(user: outside, hub: @hub, role: "member")

    action = creer!(owner: outside)
    assert_equal [ outside.id ], action.todo_recording.recordable.assignee_ids,
      "on assigne quand même : l'assignation est un fait"
    # Dans le projet de la réunion (all_access par défaut ? non : invite_only),
    # l'accès dépend du projet où la tâche vit.
    action.reparent_todo!(by: @lecteur, todolist_recording_id: closed_list.id)

    assert_not action.reload.assignee_has_project_access?
    assert_equal closed.id, action.todo_recording.bucket_id
    assert_equal outside, action.todo_assignee

    # Elle entre dans le projet : l'avertissement s'éteint tout seul.
    closed.project_memberships.create!(user: outside)
    assert MeetingAction.find(action.id).assignee_has_project_access?
  end

  test "todo_location dit « Projet · Liste », et rien quand il n'y a pas de tâche" do
    action = creer!
    assert_equal "Coordination · Weekly Academy du 9 septembre 2026", action.todo_location
    assert_nil MeetingAction.new.todo_location
  end

  # ── 2026-11-11 — la tâche naît dans un projet choisi, sans liste ────────────

  test "avec un projet choisi, la tâche naît dans ses « Tâches libres », pas dans la liste de la réunion" do
    project, _list = target_project(membres: [ @lecteur ])

    action = creer!(target_project_id: project.id, owner: @organizer)

    todo = action.todo_recording
    assert_equal project, todo.bucket
    assert todo.parent.recordable.loose, "la liste système du projet, sans liste choisie"
    assert_equal [ @organizer ], action.assignees
    assert_not Todolist.exists?(schedule_entry_id: @entry.id), "la liste de la réunion n'est pas composée"
  end

  test "un projet hors de l'offre de l'auteur est refusé au modèle, rien ne naît" do
    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @organizer, access: "invite_only")
    closed.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)

    action = @entry.meeting_actions.new(body: "Forgé", created_by: @lecteur, target_project_id: closed.id)
    assert_not action.save
    assert_includes action.errors.full_messages, I18n.t("meeting_actions.projet_refuse")
  end

  test "l'offre du formulaire reprend celle de « Mes tâches »" do
    project, _list = target_project(membres: [ @lecteur ])
    assert_includes MeetingAction.target_projects(@lecteur, @hub), project
    assert_equal QuickTask.new(user: @lecteur, hub: @hub).projects.map(&:id),
                 MeetingAction.target_projects(@lecteur, @hub).map(&:id)
  end
end
