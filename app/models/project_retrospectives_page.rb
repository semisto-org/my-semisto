# v2: the « Rétrospective » tool of a project, for the React app. It reads what
# the v1 screens read (`retrospective_boards#show`, `retrospectives#new`,
# `retrospectives#show` and its step partials), under the same door: the
# project's visible tools (`Tool.visible`), the board picked by `board_id`
# (the first one otherwise), the retro a live child of that board.
#
# No gesture lives here. Creating a retro, writing a field of the template
# (project sheet, AAR, checklist…), sticking a note, voting and deciding an
# action, commenting and boosting all go through the existing API doors
# (`POST /recordings`, `PATCH /recordings/{id}`, `/recordings/{id}/comments`,
# `/recordings/{id}/boost`, `/recordings/{id}/subscription`), where `Retrospective.start!`, `#apply_fields!`,
# `RetroNote#vote!` and `#add_action!` hold the rules and the model guards
# refuse a reader.
class ProjectRetrospectivesPage
  class UnknownBoard < StandardError; end

  attr_reader :user, :project, :hub

  def initialize(user, project, hub, board_id: nil)
    @user = user
    @project = project
    @hub = hub
    @board_id = board_id.presence
    raise UnknownBoard unless board
  end

  def writable? = project.writable_by?(user) ? true : false

  # The visible boards of the project, in tab order (v1 shows each as a tool).
  def boards
    @boards ||= project.tools.visible(hub).tab_ordered.includes(:root_recording).to_a
                       .select { |t| t.kind == "retrospective" && t.root_recording&.status == "active" }
                       .map(&:root_recording).uniq
  end

  def board
    return @board if defined?(@board)

    @board = @board_id ? boards.find { |b| b.id.to_s == @board_id.to_s } : boards.first
  end

  # The list (v1 `retrospective_boards#show`), newest first, with what the
  # « Nouvelle rétrospective » form offers.
  def as_json(*)
    retros = board.children.where(recordable_type: "Retrospective").active
                  .includes(:creator, recordable: :facilitator).order(created_at: :desc).to_a
    notes = counts(retros.map(&:id), "RetroNote")
    actions = action_counts(retros)
    header.merge(
      boards: boards.map { |b| { id: b.id, title: b.title } },
      retrospectives: retros.map do |r|
        retro = r.recordable
        summary(r).merge(notes_count: notes[r.id] || 0, actions_count: actions[retro.id] || 0,
                         creator: r.creator&.display_name, created_at: r.created_at.iso8601(3))
      end,
      kinds: Retrospective::KINDS.map { |k| { value: k, label: I18n.t("retrospectives.kinds.#{k}"), default_title: I18n.t("retrospectives.default_title.#{k}") } },
      default_held_on: (Date.current + 7).iso8601,
      members: writable? ? members : []
    )
  end

  # One retro (v1 `retrospectives#show`): every field of the template, its
  # sticky notes, its actions and the steps of the guided session.
  def retrospective(id)
    recording = board.children.where(recordable_type: "Retrospective").active.find(id)
    note_visit(recording)
    retro = recording.recordable
    header.merge(
      retrospective: summary(recording).merge(
        steps: retro.steps,
        project_sheet: Retrospective::SHEET_ROWS.index_with { |row| Retrospective::SHEET_COLUMNS.index_with { |col| retro.sheet(row, col) } },
        client_rating: retro.client_rating.to_s,
        client_liked: retro.client_liked.to_s,
        client_wished: retro.client_wished.to_s,
        key_moments: retro.key_moments.to_s,
        tensions: retro.tensions.to_s,
        aar: Retrospective::AAR_AXES.index_with { |axis| Retrospective::AAR_COLUMNS.index_with { |col| retro.aar_cell(axis, col) } },
        checklist: Retrospective::CHECKLIST_ITEMS.index_with { |item| retro.checked?(item) },
        follow_up_on: retro.follow_up_on&.iso8601,
        follow_up_observations: Retrospective::OBSERVATIONS.index_with { |key| retro.observation(key) },
        notes: retro.notes.map { |n| note_json(n) },
        votes_left: retro.votes_left(user),
        votes_per_person: Retrospective::VOTES_PER_PERSON,
        max_actions: Retrospective::MAX_ACTIONS,
        actions: retro.actions.map { |a| action_json(a) },
        actions_list: retro.actions_list&.status == "active" ? { id: retro.actions_list.id, title: retro.actions_list.title } : nil,
        # Under the session, as under every recording in v1 (`shared/boost_bar`,
        # `shared/subscribers`, `shared/comment_thread`): written once for the spine.
        **RecordingThreadFields.call(recording, viewer: user, writable: writable?)
      ),
      members: writable? ? members : []
    )
  end

  private

  # Like `retrospectives#show` in v1, opening the retro counts as a visit. A
  # comfort trace never fails the read.
  def note_visit(recording)
    RecordingVisit.touch_visit(user: user, recording: recording)
  rescue StandardError
    nil
  end

  def header
    {
      project: { id: project.id, name: project.name, hub_id: project.hub_id, writable: writable? },
      board: { id: board.id, title: board.title }
    }
  end

  def summary(recording)
    retro = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      kind: retro.kind,
      kind_label: I18n.t("retrospectives.kinds.#{retro.kind}"),
      held_on: retro.held_on&.iso8601,
      held_on_label: retro.held_on && I18n.l(retro.held_on, format: :long),
      facilitator: retro.facilitator && { id: retro.facilitator.id, name: retro.facilitator.display_name }
    }
  end

  # The people of the project who can facilitate or carry an action: v1 offers
  # `assignable_users` without the AI user.
  def members = project.assignable_users.reject(&:ai?).map { |u| { id: u.id, name: u.display_name } }

  def counts(parent_ids, type)
    Recording.where(parent_id: parent_ids, recordable_type: type).active.group(:parent_id).count
  end

  # The actions of each retro: the live to-dos of its live actions list.
  def action_counts(retros)
    lists = retros.map { |r| r.recordable.actions_list_id }.compact
    live = Recording.where(id: lists, status: "active").pluck(:id)
    todos = counts(live, "Todo")
    retros.to_h { |r| [ r.recordable.id, todos[r.recordable.actions_list_id] || 0 ] }
  end

  def note_json(recording)
    n = recording.recordable
    {
      id: recording.id,
      kind: n.kind,
      text: recording.title,
      author: recording.creator&.display_name,
      mine: recording.creator_id == user.id,
      votes_count: n.votes_count,
      voted: n.voted_by?(user) ? true : false
    }
  end

  def action_json(recording)
    todo = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      completed: todo.completed?,
      assignees: todo.assignees.map(&:display_name),
      due_on: todo.due_on&.iso8601,
      due_on_label: todo.due_on && I18n.l(todo.due_on, format: :long)
    }
  end
end
