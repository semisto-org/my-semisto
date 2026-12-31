require "test_helper"

# T5 Réunions (ISC-813/814) — le relevé d'actions au MODÈLE : validations
# (texte requis, porteur humain du hub — #876), « réglé en séance » idempotent,
# diffusion à chaque mutation (D6), et surtout LA PROMOTION : le projet cible
# est borné AU MODÈLE aux accès du promoteur — ni l'API ni la console ne
# contournent la règle —, le to-do né est un VRAI recordable de la spine, le
# lien est bidirectionnel, et l'échéance reste VIDE tant qu'on ne la donne pas.
class MeetingActionTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)      # admin du hub — voit tout
    @lecteur = users(:two)   # membre simple — c'est LUI qui borne les tests d'accès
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
  end

  def action_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :actions ])

  # Un projet cible AVEC to-dos, accessible au lecteur (all_access).
  def target_project(name: "Pépinière-école", access: "all_access", membres: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    membres.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  def creer!(attrs = {})
    @entry.meeting_actions.create!({ body: "Demander un second devis d'irrigation", created_by: @lecteur }.merge(attrs))
  end

  # ── Validations ─────────────────────────────────────────────────────────────

  test "le texte est requis" do
    action = @entry.meeting_actions.new(created_by: @lecteur)
    assert_not action.valid?
    assert action.errors[:body].any?
  end

  test "le porteur pressenti est un humain DU HUB — un id d'ailleurs est refusé au modèle" do
    foreign = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")

    action = @entry.meeting_actions.new(body: "Action forgée", created_by: @lecteur, owner_id: foreign.id)
    assert_not action.valid?
    assert action.errors[:owner].any?

    action.owner_id = @lecteur.id
    assert action.valid?, "un humain du hub est recevable comme porteur"
  end

  test "créateur et porteur sont deux références distinctes (ISC-813)" do
    action = creer!(owner: @organizer)
    assert_equal @lecteur, action.created_by
    assert_equal @organizer, action.owner
  end

  # ── Réglé en séance ────────────────────────────────────────────────────────

  test "settle!/unsettle! — idempotent, l'horodatage ne rajeunit pas" do
    action = creer!
    assert action.open?

    action.settle!
    first = action.done_inline_at
    assert action.done_inline?

    travel 1.hour do
      action.settle!
      assert_equal first, action.done_inline_at, "re-cocher ne rajeunit pas l'horodatage"
    end

    action.unsettle!
    assert_nil action.done_inline_at
    assert action.open?
  end

  # ── Live (D6) ──────────────────────────────────────────────────────────────

  test "création, édition, réglage et suppression diffusent la liste — UNE fois chacune" do
    action = nil
    assert_broadcasts action_stream, 1 do
      action = creer!
    end
    assert_broadcasts action_stream, 1 do
      action.update!(body: "Demander DEUX devis")
    end
    assert_broadcasts action_stream, 1 do
      action.settle!
    end
    assert_broadcasts action_stream, 1 do
      action.destroy!
    end
  end

  # ── Promotion (ISC-814) ────────────────────────────────────────────────────

  test "promote! crée un VRAI to-do spine dans la liste choisie, lié dans les deux sens" do
    project, list = target_project
    action = creer!(owner: @organizer)

    recording = action.promote!(by: @lecteur, todolist_recording_id: list.id, assignee_id: @organizer.id)

    assert_equal "Todo", recording.recordable_type
    assert_equal project, recording.bucket
    assert_equal list, recording.parent
    assert_equal action.body, recording.title
    todo = recording.recordable
    assert_equal [ @organizer.id ], todo.assignee_ids, "l'assigné voyage"
    assert_nil todo.due_on, "AUCUNE échéance inventée — vide par défaut"
    assert_equal recording.id, action.reload.todo_recording_id, "le lien aller"
    assert_includes todo.notes.body.to_html, schedule_entry_path_for_test,
      "le to-do garde la trace de sa réunion d'origine (lien retour)"
    assert recording.events.exists?(action: "created"), "le to-do né est journalisé comme un vrai"
  end

  test "promote! avec un project_id seul prend la première liste du projet" do
    project, list = target_project
    action = creer!

    recording = action.promote!(by: @lecteur, project_id: project.id)
    assert_equal list, recording.parent
  end

  test "promote! avec une date la pose — mais ne l'invente jamais" do
    _project, list = target_project
    action = creer!
    recording = action.promote!(by: @lecteur, todolist_recording_id: list.id, due_on: "2026-10-15")
    assert_equal Date.new(2026, 10, 15), recording.recordable.due_on
  end

  test "promote! refuse un projet hors des accès du promoteur — la borne est AU MODÈLE" do
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    action = creer!

    assert_raises(MeetingAction::ProjectOffLimits) do
      action.promote!(by: @lecteur, todolist_recording_id: closed_list.id)
    end
    assert_raises(MeetingAction::ProjectOffLimits) do
      action.promote!(by: @lecteur, project_id: closed_list.bucket_id)
    end
    assert_nil action.reload.todo_recording_id, "rien n'est né"
  end

  test "une action promue ne se re-promeut pas" do
    _project, list = target_project
    action = creer!
    action.promote!(by: @lecteur, todolist_recording_id: list.id)

    assert_raises(MeetingAction::AlreadyPromoted) do
      action.promote!(by: @lecteur, todolist_recording_id: list.id)
    end
  end

  test "promote! vers un projet sans todoset est un refus nommé" do
    without = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @organizer, access: "all_access")
    action = creer!
    assert_raises(MeetingAction::NoTodolist) do
      action.promote!(by: @lecteur, project_id: without.id)
    end
  end

  test "l'assigné est re-filtré au modèle : un id d'un autre hub ne s'assigne pas" do
    _project, list = target_project
    foreign = User.create!(email_address: "ailleurs2@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    action = creer!

    recording = action.promote!(by: @lecteur, todolist_recording_id: list.id, assignee_id: foreign.id)
    assert_empty recording.recordable.assignee_ids
  end

  # Retour Michael (2026-10-13) — une action se confie à PLUSIEURS personnes.
  test "assign! pose plusieurs assignés sur la tâche née, le premier devient porteur, l'étranger est ignoré" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    foreign = User.create!(email_address: "ailleurs3@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    action = creer!
    assert action.promoted?

    action.assign!([ @lecteur.id, foreign.id, @organizer.id ])
    assert_equal [ @lecteur.id, @organizer.id ].sort, action.todo_recording.recordable.assignee_ids.sort
    assert_equal @lecteur, action.reload.owner
    assert_equal [ @lecteur.id, @organizer.id ].sort, action.assignee_ids.sort

    action.assign!([])
    assert_empty action.todo_recording.recordable.reload.assignee_ids
    assert_nil action.reload.owner_id
  end

  test "assign! sans tâche née ne garde que le porteur ; il diffuse même si seul le to-do bouge" do
    action = creer!
    assert_not action.promoted?
    action.assign!([ @organizer.id, @lecteur.id ])
    assert_equal [ @organizer ], action.reload.assignees

    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    promoted = creer!(owner: @organizer)
    assert_broadcasts action_stream, 1 do
      promoted.assign!([ @organizer.id, @lecteur.id ])
    end
  end

  test "l'avertissement d'accès regarde TOUS les assignés, et nomme celui qui ne verra pas la tâche" do
    _project, list = target_project(access: "invite_only", membres: [ @lecteur ])
    without_access = User.create!(email_address: "sansacces@example.com", password: "password", full_name: "Zoé Sansaccès")
    Membership.create!(user: without_access, hub: @hub, role: "member")
    action = creer!
    action.promote!(by: @lecteur, todolist_recording_id: list.id, assignee_id: @lecteur.id)
    assert action.assignee_has_project_access?

    action.assign!([ @lecteur.id, without_access.id ])
    assert_not action.assignee_has_project_access?
    assert_equal without_access, action.todo_assignee
  end

  test "promotion_targets ne propose que les couples projet·liste accessibles au promoteur" do
    _open, open_list = target_project
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])

    targets = MeetingAction.promotion_targets(@lecteur, @hub)
    ids = targets.map(&:last)
    assert_includes ids, open_list.id
    assert_not_includes ids, closed_list.id, "un projet invite_only hors adhésion ne s'offre pas"
    assert_includes targets.map(&:first), "Pépinière-école · Aménagements"
  end

  # ── ISC-1453→1455 (CA du 2026-09-21) — groupement, projets, liste neuve ────

  test "promotion_groups groupe les listes PAR PROJET, projets par nom, listes dans l'ordre du todoset" do
    nursery, layouts = target_project
    academy, cursus = target_project(name: "Academy")
    todoset = academy.tools.find_by(kind: "todoset").root_recording
    admin = Recording.compose!(bucket: academy, creator: @organizer, parent: todoset, recordable: Todolist.new,
                               title: "Administratif", position: 5)
    _closed, _closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])

    groups = MeetingAction.promotion_groups(@lecteur, @hub)
    assert_equal [ academy, nursery ], groups.map(&:first), "projets par nom, le fermé absent"
    assert_equal [ cursus.id, admin.id ], groups.first.last.map(&:id), "listes dans l'ordre du todoset"
    assert_equal [ layouts.id ], groups.last.last.map(&:id)
    # La forme à plat en dérive, dans le même ordre.
    assert_equal [ "Academy · Aménagements", "Academy · Administratif", "Pépinière-école · Aménagements" ],
                 MeetingAction.promotion_targets(@lecteur, @hub).map(&:first)
  end

  test "promotion_projects ne propose que les projets où l'on ÉCRIT et qui ont l'outil To-dos" do
    nursery, _list = target_project
    _closed, _closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    empty = Project.create!(hub: @hub, name: "Tout neuf", kind: "circle", creator: @organizer, access: "all_access")
    empty.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    without_todos = Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @organizer, access: "all_access")

    projects = MeetingAction.promotion_projects(@lecteur, @hub)
    assert_includes projects, nursery
    assert_includes projects, empty, "un projet outillé mais sans aucune liste est exactement le cas du geste"
    assert_not_includes projects, without_todos
    assert_not_includes projects, Project.find_by!(name: "Comité restreint")
    assert_not_includes projects, @project, "Coordination n'a que le calendrier"
  end

  test "promote_into_new_list! crée la liste par la spine PUIS y déplace la tâche, dans une seule transaction" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    target, _list = target_project
    action = creer!
    assert action.promoted?, "décor : née avec sa tâche"
    todo_recording = action.todo_recording

    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 0 do
      action.promote_into_new_list!(by: @lecteur, project_id: target.id, name: " Rentrée  2026 ")
    end
    list = todo_recording.reload.parent
    assert_equal "Rentrée 2026", list.title
    assert_equal target.id, list.bucket_id
    assert_equal target.tools.find_by(kind: "todoset").root_recording, list.parent, "une liste ORDINAIRE du todoset"
    assert_equal @lecteur, list.creator
    assert_equal target.id, todo_recording.bucket_id
    assert_includes MeetingAction.promotion_targets(@lecteur, @hub).map(&:last), list.id
  end

  test "promote_into_new_list! compose la tâche quand elle n'est pas née (projet de réunion sans To-dos)" do
    target, _list = target_project
    action = creer!
    assert_not action.promoted?

    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 1 do
      action.promote_into_new_list!(by: @lecteur, project_id: target.id, name: "Après le CA", assignee_id: @organizer.id)
    end
    assert_equal "Après le CA", action.reload.todo_recording.parent.title
    assert_equal [ @organizer.id ], action.todo_recording.recordable.assignee_ids
  end

  test "promote_into_new_list! refuse AU MODÈLE un projet fermé, un projet sans To-dos, un nom vide — et rien ne naît" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    closed, _closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    without_todos = Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @organizer, access: "all_access")
    target, _list = target_project
    action = creer!
    origin = action.todo_recording.parent_id

    assert_no_difference -> { Todolist.count } do
      assert_raises(MeetingAction::ProjectOffLimits) do
        action.promote_into_new_list!(by: @lecteur, project_id: closed.id, name: "Forgée")
      end
      assert_raises(MeetingAction::ProjectOffLimits) do
        action.promote_into_new_list!(by: @lecteur, project_id: nil, name: "Forgée")
      end
      assert_raises(MeetingAction::NoTodolist) do
        action.promote_into_new_list!(by: @lecteur, project_id: without_todos.id, name: "Forgée")
      end
      assert_raises(ArgumentError) do
        action.promote_into_new_list!(by: @lecteur, project_id: target.id, name: "   ")
      end
    end
    assert_equal origin, action.todo_recording.reload.parent_id, "la tâche n'a pas bougé"
  end

  # ── La REPRISE (T6, ISC-817) ───────────────────────────────────────────────

  # Deux éditions du même type, dans le même hub — le décor minimum de la
  # continuité : juin porte les actions, septembre les reprend.
  def two_editions!
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    following = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: @entry.starts_at + 90.days, meeting_type: type),
      title: "Semisto Day — hiver").recordable
    following.designate_organizers!([ @organizer.id ])
    following
  end

  test "carry_forward! recrée l'action dans l'édition suivante, porteur et provenance intacts" do
    following = two_editions!
    source = creer!(owner: @organizer)

    resumption = source.carry_forward!(to: following, by: @lecteur)

    assert_equal following.id, resumption.schedule_entry_id
    assert_equal source.body, resumption.body
    assert_equal @organizer.id, resumption.owner_id, "le porteur voyage"
    assert_equal source.id, resumption.carried_from_id, "la provenance est gardée"
    assert_equal @lecteur, resumption.created_by, "c'est celui qui reprend qui crée la ligne"
    assert_equal [ resumption.id ], source.reload.carried_to.map(&:id)
  end

  test "carry_forward! est IDEMPOTENT — reprendre deux fois ne double pas la ligne" do
    following = two_editions!
    source = creer!

    first = source.carry_forward!(to: following, by: @lecteur)
    second = source.carry_forward!(to: following, by: @organizer)

    assert_equal first.id, second.id
    assert_equal 1, MeetingAction.where(schedule_entry_id: following.id).count
  end

  test "on ne reprend PAS une action soldée" do
    following = two_editions!
    source = creer!
    source.settle!

    assert_raises(MeetingAction::AlreadySettled) { source.carry_forward!(to: following, by: @lecteur) }
  end

  test "on ne reprend QUE depuis l'édition précédente telle que CE lecteur la voit" do
    following = two_editions!
    # Une réunion d'un projet FERMÉ au lecteur, plus récente que juin : pour
    # l'orga elle EST l'édition précédente, pour le lecteur elle n'existe pas.
    closed = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle", creator: @organizer,
                            access: "invite_only")
    closed.project_memberships.create!(user: @organizer)
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    secret = Recording.compose!(bucket: closed, creator: @organizer, parent: calendar,
      recordable: ScheduleEntry.new(starts_at: @entry.starts_at + 1.day, meeting_type: @entry.meeting_type),
      title: "Semisto Day — huis clos").recordable
    hidden = secret.meeting_actions.create!(body: "Ce que le lecteur ne voit pas", created_by: @organizer)

    assert_raises(MeetingAction::NotPreviousEdition) { hidden.carry_forward!(to: following, by: @lecteur) }
    assert_nothing_raised { hidden.carry_forward!(to: following, by: @organizer) }
  end

  test "un porteur qui a quitté le hub laisse une reprise SANS porteur, pas une erreur" do
    following = two_editions!
    leaver = User.create!(email_address: "partant@example.com", password: "password", full_name: "Partant")
    Membership.create!(user: leaver, hub: @hub, role: "member")
    source = creer!(owner: leaver)
    leaver.memberships.find_by(hub: @hub).destroy!

    resumption = source.carry_forward!(to: following, by: @lecteur)
    assert_nil resumption.owner_id
  end

  test "carried_source_ids nomme ce qui est DÉJÀ repris dans une édition" do
    following = two_editions!
    source_resumption = creer!
    other = creer!(body: "Pas encore reprise")
    source_resumption.carry_forward!(to: following, by: @lecteur)

    ids = MeetingAction.carried_source_ids(following)
    assert_includes ids, source_resumption.id
    assert_not_includes ids, other.id
  end

  # ── Fusion de comptes ──────────────────────────────────────────────────────

  test "la fusion réécrit owner_id ET created_by_id vers le survivant" do
    duplicate = User.create!(email_address: "doublon@example.com", password: "password", full_name: "Doublon")
    Membership.create!(user: duplicate, hub: @hub, role: "member")
    action = creer!(created_by: duplicate, owner: duplicate)

    @lecteur.merge_into!(duplicate, actor: @organizer)

    action.reload
    assert_equal @lecteur.id, action.owner_id
    assert_equal @lecteur.id, action.created_by_id
  end

  private

  def schedule_entry_path_for_test
    Rails.application.routes.url_helpers.schedule_entry_path(@recording)
  end
end
