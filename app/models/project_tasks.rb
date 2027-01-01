# v2 : l'onglet « Tâches » d'un projet, c'est-à-dire son todoset : les tâches
# libres, puis les listes dans l'ordre v1, leurs groupes, leurs tâches.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout parmi ceux qu'on peut OUVRIR dans un de ses hubs
#     (`Project.openable_by`, la porte de `todosets#show`) ; un hub dont on
#     n'est pas membre, une session Academy fermée : introuvable ;
#   · « lecture seule » = `Project#read_only_for?`, la garde du modèle que
#     l'écran v1 lit aussi (`read_only?`). Un projet archivé s'écrit
#     toujours, comme en v1 : seul son salon se fige (2026-10-07) ; `archived`
#     n'est qu'une pastille ;
#   · la matière vient de `TodosetBoard`, la même que l'écran v1 (ordre des
#     listes, tâches libres, listes terminées, décomptes groupés), et le dépli
#     des listes terminées est la préférence retenue par l'écran v1 (#792).
# Les gestes (cocher, ajouter) passent par les portes existantes de l'API,
# avec le hub du projet en X-Hub-Id.
class ProjectTasks
  # Ce que chaque ligne lit de sa tâche, chargé une fois pour tout l'onglet.
  PRELOADED = [ :assignees, :rich_text_notes, { series_parent: :recording } ].freeze

  attr_reader :user, :project

  # Le projet `id`, s'il est ouvrable par `user` dans un de ses hubs ; sinon nil.
  def self.find(user, id)
    hub_ids = user.memberships.pluck(:hub_id)
    project = Project.where(hub_id: hub_ids).find_by(id: id)
    project if project && Project.openable_by(user, project.hub).exists?(id: project.id)
  end

  # `q` : le « Filtrer… » de la v1 (`TodosetBoard`), un filtre de VUE (le titre ET le corps des tâches, accents
  # ignorés) : une liste dont le TITRE correspond reste entière, une liste sans correspondance disparaît.
  # `gestures: false` : l'appelant n'offre ni abonnement à l'outil ni gestes groupés (la lentille Academy › Tâches, comme la v1) ;
  # `subscriber`, `people` et `targets` ne sont alors pas calculés (faux et vides).
  def initialize(user, project, q: nil, gestures: true)
    @user = user
    @project = project
    @actions = gestures
    @q = q.is_a?(String) ? q.strip.presence : nil
  end

  # L'outil Tâches du projet, s'il est installé, actif, et offert par le hub.
  def todoset
    return @todoset if defined?(@todoset)
    # « Tâches » du collectif : le todoset hors projet du seau `Library`.
    return @todoset = project.ensure_todoset!(user) if collective?

    # Le premier outil Tâches installé (ordre d'id) : sans ordre, PostgreSQL rend l'un ou l'autre.
    tool = project.tools.enabled.where(kind: "todoset").order(:id).first
    @todoset = tool && Tool.hub_offers?("todoset", project.hub) ? tool.root_recording : nil
    @todoset = nil if @todoset && @todoset.status != "active"
    @todoset
  end

  # La section « Tâches » du hub (hors projet) plutôt que l'onglet d'un projet.
  def collective? = project.is_a?(Library)

  def as_json(*)
    {
      date: Date.current.iso8601,
      project: {
        id: project.id, name: (collective? ? todoset&.title : project.name), hub_id: project.hub_id,
        archived: project.status == "archived",
        read_only: project.read_only_for?(user),
        collective: collective?,
        tools: tools
      },
      todoset: todoset && table
    }
  end

  private

  # Les onglets voisins s'ouvrent dans la v1, par la racine de leur outil.
  def tools
    return {} if collective?

    roots = project.tools.visible(project.hub).where(kind: %w[message_board vault]).includes(:root_recording)
    roots.to_h { |t| [ t.kind == "vault" ? :documents : :messages, t.root_recording&.id ] }
  end

  def table
    board = TodosetBoard.new(todoset, q: @q, user: @user)
    @filter = board.todo_filter
    @whole = board.whole_list_ids
    lists = board.lists.to_a
    ActiveRecord::Associations::Preloader.new(records: lists, associations: { recordable: [ :rich_text_description, :responsible ] }).call
    groups = Recording.where(recordable_type: "TodoGroup", parent_id: lists.map(&:id)).active
                       .order(:position, :created_at).group_by(&:parent_id)
    containers = lists.map(&:id) + groups.values.flatten.map(&:id)
    tasks = Recording.where(recordable_type: "Todo", parent_id: containers).active
                      .order(:position, :created_at).includes(recordable: PRELOADED).group_by(&:parent_id)
    free = (board.loose_todos + board.loose_done)
    ActiveRecord::Associations::Preloader.new(records: free, associations: { recordable: PRELOADED }).call
    @subtasks = board.subtask_counts
    @comment_rows = board.comment_counts
    @access = collective? ? TodolistAudience.groups_by_list(lists.map(&:id)) : {}
    @origins = project.academy? ? TodoOrigins.for(tasks.values.flatten.map(&:id) + free.map(&:id)) : {}

    {
      id: todoset.id,
      title: todoset.title,
      # #792 : « Afficher les listes terminées », retenu par personne et par outil.
      shown_finished_lists: user.view_preference("todoset:#{todoset.id}:completed_lists") == "1",
      # Le filtre en vigueur (v1 : sous un filtre, les listes terminées ne se replient plus, la recherche l'emporte).
      filter: @q,
      # « Me notifier quand des tâches sont ajoutées » (v1 ISC-890) : l'abonnement de la personne à l'OUTIL.
      subscriber: @actions && todoset.subscribed?(user),
      # Les gestes groupés (v1 #791), pour qui écrit : les personnes à assigner (`assignable_users`, comme `members` de la v1)
      # et les conteneurs où ranger un lot (listes et groupes, jamais la liste système des tâches libres).
      people: people,
      targets: targets(board, lists),
      # « Déplacer… » du ••• de la page (v1 `todosets#move`, ISC-889) : les projets
      # où l'on écrit, le même choix que `gestures` de la spine. Vide en lecture seule.
      destinations: destinations,
      free: {
        list_id: board.loose_list&.id,
        tasks: board.loose_todos.map { row(_1) },
        completed: board.loose_done.map { row(_1) }
      },
      lists: lists.filter_map { |l| list(l, groups.fetch(l.id, []), tasks, board.completed_list_ids.include?(l.id)) }
    }
  end

  def people
    return [] if !@actions || project.read_only_for?(user)

    project.assignable_users.map { |u| { id: u.id, name: u.display_name } }.sort_by { _1[:name].to_s.downcase }
  end

  def targets(board, lists)
    return [] if !@actions || project.read_only_for?(user)

    titles = lists.to_h { [ _1.id, _1.title ] }
    board.bulk_targets.map do |c|
      { id: c.id, title: c.title, list: (titles[c.parent_id] if c.parent_id != todoset.id) }
    end
  end

  def destinations
    return [] if collective? || project.read_only_for?(user)

    Project.accessible_to(user, project.hub).where.not(id: project.id).order(:name)
           .map { |p| { id: p.id, name: p.name, hq: p.hq? } }.sort_by { |d| d[:hq] ? 0 : 1 }
  end

  def list(recording, groups, tasks, finished)
    all = tasks.fetch(recording.id, []) + groups.flat_map { tasks.fetch(_1.id, []) }
    # Sous un filtre (v1 `todosets/_lists`) : seules les tâches retenues, sauf dans une liste trouvée par son titre ;
    # une liste sans aucune tâche retenue (et dont le titre ne correspond pas) disparaît.
    whole = @filter.nil? || @whole.include?(recording.id)
    guard = ->(ts) { whole ? ts : ts.select { @filter.include?(_1.id) } }
    return nil unless whole || guard.call(all).any?

    in_progress = ->(ts) { guard.call(ts.reject { _1.recordable.completed? }) }
    in_groups = groups.filter_map do |g|
      ts = in_progress.call(tasks.fetch(g.id, []))
      next if !whole && guard.call(tasks.fetch(g.id, [])).empty?

      { id: g.id, title: g.title, tasks: ts.map { row(_1) } }
    end
    {
      id: recording.id,
      title: recording.title,
      description: recording.recordable.description.to_plain_text.to_s.squish.presence,
      finished: finished,
      tasks: in_progress.call(tasks.fetch(recording.id, [])).map { row(_1) },
      groups: in_groups,
      # Comme la v1 : les accomplies de toute la liste (groupes compris), sous le
      # pli, dans l'ordre `position, created_at` de la liste entière (NULLS LAST).
      completed: guard.call(all).select { _1.recordable.completed? }
                       .sort_by { [ _1.position.nil? ? 1 : 0, _1.position.to_i, _1.created_at ] }
                       .map { |r| collective? ? row(r).merge(group_id: (r.parent_id unless r.parent_id == recording.id)) : row(r) }
    }.merge(collective? ? mini_project(recording) : {})
  end

  # What makes a list of the section a mini-project, and who it is kept to
  # (empty: every active member). The steps are the groups; a completed to-do
  # says which one it belongs to (`group_id`).
  def mini_project(recording)
    list = recording.recordable
    responsible = list.responsible
    { mini_project: list.mini_project, objective: list.objective, ends_on: list.ends_on&.iso8601,
      responsible: responsible && { id: responsible.id, name: responsible.display_name },
      access_groups: @access.fetch(recording.id, []) }
  end

  def row(recording)
    todo = recording.recordable
    st = @subtasks[recording.id]
    {
      id: recording.id,
      title: recording.title,
      completed: todo.completed?,
      due_on: todo.due_on&.iso8601,
      # Une série (récurrence) ne se coche pas : ce sont ses occurrences qui se cochent.
      completable: !todo.series?,
      recurrence: recurrence(todo),
      assignees: todo.assignees.map { |u| { id: u.id, name: u.display_name } },
      subtasks: st && { total: st[:total], done: st[:done] },
      comments: @comment_rows.fetch(recording.id, 0),
      notes: todo.notes.present?,
      # D'où vient la tâche d'une activité : son workflow, ou une réunion (`TodoOrigins`).
      origin: @origins&.dig(recording.id)
    }
  end

  # Comme la v1 : une série porte ↻ à la place de la case (nommée par sa règle),
  # une occurrence porte ↻ qui mène à sa série.
  def recurrence(todo)
    if todo.series?
      { role: "series", label: todo.recurrence_label, series_id: nil }
    elsif todo.instance?
      { role: "instance", label: todo.series_parent&.recurrence_label, series_id: todo.series_parent&.recording&.id }
    end
  end
end
