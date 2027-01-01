# v2: the page of one to-do (`TodosController#show` in v1), for the React app.
#
# No access rule is rewritten here:
#   · the project arrives already resolved in `Project.openable_by` of ITS hub
#     (the controller, like the Tasks tab);
#   · the to-do must live under the project's To-dos tool as the tab sees it
#     (`ProjectTasks#todoset`: tool enabled, offered by the hub, root active),
#     at any depth (a list, a group, or under another to-do as a subtask). A
#     card subtask, a retrospective action or a to-do in the trash answer 404;
#   · writing is offered only where `Project#writable_by?` says so, like
#     `read_only?` on the v1 screen; the writes themselves go through the
#     existing API doors (`PATCH /todos/{id}`, `/recordings/{id}/...`), where
#     `ProjectWriteGuarded` refuses at the model.
#
# Rich text leaves as `*_html` RENDERED by ActionText, so through its sanitizer:
# it is the only HTML the React app injects.
class ProjectTodoPage
  attr_reader :user, :project, :hub, :todo

  def initialize(user, project, hub, todo_id)
    @user = user
    @project = project
    @hub = hub
    todoset = ProjectTasks.new(user, project).todoset
    raise ActiveRecord::RecordNotFound unless todoset

    @todo = Recording.where(bucket: project, recordable_type: "Todo").where.not(status: "trashed")
                     .includes(:creator, recordable: [ :rich_text_notes, :assignees, :completion_watchers, :completer ])
                     .find(todo_id)
    raise ActiveRecord::RecordNotFound unless @todo.ancestor_todoset&.id == todoset.id && chain_active? && LibraryAccess.open_carrier?(user, @todo)

    @todoset = todoset
  end

  def as_json(*)
    writable = project.writable_by?(user)
    t = todo.recordable
    {
      project: { id: project.id, name: (collective? ? @todoset.title : project.name), hub_id: project.hub_id,
                 archived: project.status == "archived", writable: writable, collective: collective? },
      todoset: { id: @todoset.id, title: @todoset.title },
      list: list_ref,
      group: (todo.parent if todo.parent&.recordable_type == "TodoGroup")&.then { { id: _1.id, title: _1.title } },
      parent_todo: (todo.parent if todo.parent&.recordable_type == "Todo")&.then { { id: _1.id, title: _1.title } },
      todo: {
        id: todo.id,
        title: todo.title,
        status: todo.status,
        completed: t.completed?,
        completed_at: t.completed_at&.iso8601,
        completer: person(t.completer),
        creator: person(todo.creator),
        created_at: todo.created_at.iso8601,
        due_on: t.due_on&.iso8601,
        notes_html: html(t.notes, "h1" => "h2"),
        # The notes the editor can keep (every attachment kind, see `RichEditor`) are edited
        # on this page, from their source (attachments described); the others stay as they are.
        notes_editable: editable_notes?(t),
        notes_source_html: (RichBodyWithAttachments.source_html(t.notes) if editable_notes?(t) && writable),
        assignees: t.assignees.map { person(_1) },
        completion_watchers: t.completion_watchers.map { person(_1) },
        recurrence: recurrence(t),
        repeat: repeat(t, writable),
        up_next: up_next(t, writable),
        nest_hosts: nest_hosts(t, writable)
      },
      subtasks: subtasks,
      comments: comments,
      boosts: todo.boosts.includes(:booster).order(:created_at).map { |b| { id: b.id, content: b.content, author: person(b.booster), mine: b.removable_by?(user) } },
      subscribers: todo.subscriptions.includes(:user).order(:created_at).filter_map { |s| person(s.user) },
      subscribed: todo.subscribed?(user),
      references: RecordingThread.references(todo, user),
      # Who can be assigned or told: the people of the project (v1 `people_candidates`,
      # never Nova), bounded to whom the API accepts (`assignable_users`).
      people: writable ? people : []
    }
  end

  # A to-do of the hub's « Tâches » section (no project), not of a project's tab.
  def collective? = project.is_a?(Library)

  private

  # A to-do whose list or parent to-do went to the trash is not reachable from
  # the tab any more: the page answers 404 like v1's scope does.
  def chain_active?
    node = todo.parent
    while node && node.recordable_type != "Todoset"
      return false if node.status == "trashed"

      node = node.parent
    end
    true
  end

  def list_ref
    list = todo.ancestor_todolist
    return nil if list.nil? || list.recordable.try(:loose)

    { id: list.id, title: list.title }
  end

  def editable_notes?(t) = t.notes.blank? || RichEditor.readable_back_with_attachments?(t.notes)

  # The « Répéter » field (v1 todos/show): offered on a to-do with a due date that is not an
  # occurrence (the schedule belongs to the series), to whoever can write. `rule` is the stored
  # key, `options` the v1 palette in its order, `until` the optional last date.
  def repeat(t, writable)
    return nil unless writable && !t.instance? && t.due_on

    { rule: t.recurrence.presence || "none",
      until: t.recurrence_until&.iso8601,
      options: Todo::RECURRENCES.map { |key| { value: key, label: Todo.recurrence_label(key) } } }
  end

  # « Tâche prioritaire » (v1 `_todo_line_menu`) : offerte à qui écrit, sur une tâche ni
  # cochée ni série ; `on` dit si elle est dans la liste de la personne. Hors offre : nil.
  def up_next(t, writable)
    return nil unless writable && !t.completed? && !t.series?

    { on: UpNextItem.exists?(user: user, recording_id: todo.id) }
  end

  # « Ranger sous une tâche » (v1 `nest_hosts_for`, `_todo_line`) : les tâches voisines (celles
  # du même conteneur) qui peuvent accueillir celle-ci. Vide si la tâche n'est pas de liste,
  # est une série ou une occurrence, porte déjà des sous-tâches, ou ne peut pas écrire.
  def nest_hosts(t, writable)
    return [] unless writable && Recording::TODO_CONTAINER_TYPES.include?(todo.parent&.recordable_type)
    return [] if t.series? || t.instance?
    return [] if todo.children.where(recordable_type: "Todo").active.exists?

    todo.parent.children.where(recordable_type: "Todo").active.where.not(id: todo.id)
        .order(:position, :created_at).map { { id: _1.id, title: _1.title } }
  end

  def recurrence(t)
    if t.series?
      instances = TodoSeries.new(t).instances.map do |occ|
        { id: occ.id, title: occ.title, completed: occ.recordable.completed?, due_on: occ.recordable.due_on&.iso8601 }
      end
      { role: "series", label: t.recurrence_label, series: nil, instances: instances }
    elsif t.instance?
      series = t.series_parent&.recording
      { role: "instance", label: t.series_parent&.recurrence_label, series: series && { id: series.id, title: series.title }, instances: [] }
    end
  end

  def subtasks
    todo.children.where(recordable_type: "Todo").active.order(:position, :created_at)
        .includes(recordable: :assignees).map do |s|
      st = s.recordable
      { id: s.id, title: s.title, completed: st.completed?, due_on: st.due_on&.iso8601, assignees: st.assignees.map { person(_1) } }
    end
  end

  # Each comment carries what its ••• menu reads (`CommentMenuFields`, shared
  # with the meeting page).
  def comments
    list = todo.comments.includes(:creator, recordable: [ :rich_text_body, { voice_note_attachment: :blob } ]).to_a
    menu = CommentMenuFields.new(list, viewer: user, writable: project.writable_by?(user))
    list.map do |c|
      comment = c.recordable
      {
        id: c.id,
        author: comment.inbound? ? { id: nil, name: comment.author_label } : person(c.creator),
        created_at: c.created_at.iso8601(3),
        body_html: html(comment.body, "h1" => "h3", "h2" => "h3"),
        voice_note: RecordingThread.voice_note(comment.voice_note)
      }.merge(menu.for(c))
    end
  end

  def people
    allowed = todo.assignable_users.pluck(:id).to_set
    project.people_candidates.select { allowed.include?(_1.id) }.map { person(_1) }
  end

  def person(u) = u && { id: u.id, name: u.display_name }

  # ActionText's render, attachments included, and sanitized. Rich-text headings
  # go down under the page's own (`h1` => `h2`), so the outline stays right.
  def html(rich_text, headings = {})
    return nil if rich_text&.body.blank?

    fragment = Nokogiri::HTML5.fragment(rich_text.to_s)
    headings.each { |from, to| fragment.css(from).each { _1.name = to } }
    fragment.to_html
  end
end
