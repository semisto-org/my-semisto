# Les gestes d'une TÂCHE tels que l'écran les fait : naître (à sa place dans la
# liste, avec notes, assignés, guetteurs, sous-tâches et série), se corriger
# (par clé présente), se ranger.
#
# Tout vivait dans `TodosController` — insertion au milieu d'une liste,
# sous-tâches alignées par index, édition des sous-tâches déjà là, règle de
# récurrence. L'API polymorphe n'en connaissait qu'une partie et l'aurait
# recopiée. Parité interface ↔ API (2026-10-05) : les deux portes appellent ce
# point unique, et ne gardent que leur façon de RÉPONDRE.
class TodoComposer
  # 2e relecture #292 : assigner quelqu'un qui ne voit pas le projet lui poserait
  # une tâche invisible, une Notification et un push avec son titre (voire d'un
  # autre hub). Refusé AVANT toute écriture, comme `PATCH /recordings/:id/assignees`.
  class NotProjectMembers < StandardError
    attr_reader :user_ids

    def initialize(user_ids)
      @user_ids = user_ids
      super("not_project_members: #{user_ids.join(', ')}")
    end
  end

  # Les personnes demandées qui ne sont ni dans `place.assignable_users` (un
  # recording ou son seau) ni
  # déjà assignées (`already`) lèvent `NotProjectMembers`. Un assigné déjà présent
  # qui a quitté le projet reste accepté au renvoi du formulaire. Les clés
  # d'ids sont lues telles qu'elles viennent du formulaire (blancs écartés).
  def self.clamp_assignees!(place, *lists, already: [])
    requests = lists.flat_map { |l| Array(l) }.reject(&:blank?).map(&:to_i).uniq - Array(already).map(&:to_i)
    return if requests.empty?

    intruder = requests - place.assignable_users.where(id: requests).pluck(:id)
    raise NotProjectMembers, intruder if intruder.any?
  end

  # #598/#601 — la naissance complète. `attrs` porte les clés du formulaire :
  # title, due_on, notes, recurrence, recurrence_until, assignee_ids,
  # completion_watcher_ids, subtask_titles, subtask_assignee_ids, subtask_due_ons.
  # `after` (T-f) insère SOUS une tâche, `at_top` (T-l) en tête de liste.
  #
  # `clamp: false` : réservé à l'Academy, dont la lentille « Tâches » confie
  # une tâche à n'importe quel humain du hub, projet fermé compris (v1 : tests
  # `api_my_academy_lens_test`). Tout autre appelant est borné au projet.
  def self.add!(list, creator:, attrs:, after: nil, at_top: false, clamp: true)
    attrs = attrs.to_h.with_indifferent_access
    clamp_assignees!(list, attrs[:assignee_ids], attrs[:subtask_assignee_ids]) if clamp
    recording = Recording.compose!(
      bucket: list.bucket, creator: creator, parent: list,
      position: insertion_position(list, after: after, at_top: at_top),
      recordable: Todo.new(due_on: attrs[:due_on].presence,
                           **TodoSeries.recurrence_attributes(recurrence: attrs[:recurrence],
                                                              due_on: attrs[:due_on],
                                                              recurrence_until: attrs[:recurrence_until])),
      title: attrs[:title]&.squish
    )
    todo = recording.recordable
    todo.update!(notes: attrs[:notes]) if attrs[:notes].present?
    ids = Array(attrs[:assignee_ids]).reject(&:blank?)
    todo.assignee_ids = ids if ids.any?
    # #600 — « Quand c'est fait » : le bornage aux membres vit sur `Todo`. Le
    # champ caché vide traverse toujours, d'où le `.any?`.
    watchers = Array(attrs[:completion_watcher_ids]).reject(&:blank?)
    todo.completion_watcher_ids = watchers if watchers.any?
    compose_subtasks(recording, attrs[:subtask_titles], creator: creator,
                                assignee_ids: attrs[:subtask_assignee_ids], due_ons: attrs[:subtask_due_ons])
    # La première occurrence naît TOUT DE SUITE : une série qui n'aurait rien à
    # cocher avant le prochain passage du job serait une liste vide au retour.
    TodoSeries.new(todo).seed! if todo.series?
    recording.record_event!(actor: creator, action: "created")
    recording
  end

  # Éditer une tâche PAR CLÉ PRÉSENTE (titre, échéance, notes, assignés,
  # guetteurs, sous-tâches à ajouter ou à corriger, règle de récurrence, case
  # « fait »). Sans la clé, rien ne bouge — éditer un titre n'achève rien.
  def self.revised!(recording, attrs, actor:)
    attrs = attrs.to_h.with_indifferent_access
    todo = recording.recordable
    # Avant TOUTE écriture : un assigné déjà présent reste accepté.
    clamp_assignees!(recording, (attrs[:assignee_ids] if attrs.key?(:assignee_ids)), already: todo.assignee_ids)
    clamp_assignees!(recording, attrs[:subtask_assignee_ids]) if attrs[:subtask_titles].present?
    recording.update!(title: attrs[:title]) if attrs.key?(:title) && attrs[:title].present?
    fields = {}
    fields[:due_on] = attrs[:due_on].presence if attrs.key?(:due_on)
    fields[:notes] = attrs[:notes] if attrs.key?(:notes)
    todo.update!(fields) if fields.any?
    todo.assignee_ids = Array(attrs[:assignee_ids]).reject(&:blank?) if attrs.key?(:assignee_ids)
    # #600 — la clé PRÉSENTE mais vide vide la liste.
    todo.completion_watcher_ids = Array(attrs[:completion_watcher_ids]) if attrs.key?(:completion_watcher_ids)
    if attrs[:subtask_titles].present?
      compose_subtasks(recording, attrs[:subtask_titles], creator: actor,
                                  assignee_ids: attrs[:subtask_assignee_ids], due_ons: attrs[:subtask_due_ons])
    end
    apply_subtask_edits(recording, attrs[:subtasks], actor: actor)
    apply_recurrence(todo, attrs)
    # Finitions 2026-08-05 — cocher achève par `complete!` (guetteurs #600
    # compris), décocher rouvre. Une SÉRIE ne se coche pas (#601).
    if attrs.key?(:completed) && !todo.series?
      desired = ActiveModel::Type::Boolean.new.cast(attrs[:completed]) || false
      if desired && !todo.completed?
        todo.complete!(by: actor)
      elsif !desired && todo.completed?
        todo.reopen!
      end
    end
    todo
  end

  # ISC-613 — le drag & drop : l'ordre COMPLET du conteneur `[{ id:, position: }]`.
  # Un id d'un AUTRE conteneur est d'abord déménagé (`move_to_list!`, les gardes
  # de « Déplacer »), puis positionné. `scope` est la portée de qui demande.
  def self.reorder!(container, entries, scope:, actor:)
    Recording.transaction do
      Array(entries).each do |entry|
        entry = entry.to_h.with_indifferent_access
        todo = scope.where(recordable_type: "Todo").find(entry[:id].to_i)
        todo.move_to_list!(container, actor: actor) if todo.parent_id != container.id
        todo.update!(position: entry[:position].to_i)
      end
    end
  end

  # #823 — « Out of Office » : qui, parmi les assignés, est absent. L'absence
  # informe, elle n'interdit pas — chaque porte le DIT à sa façon.
  def self.absent_assignees(todo)
    todo.assignees.select { |u| u.respond_to?(:away?) && u.away? }
  end

  # T-f — où la tâche naît dans la liste (VISUAL-SPEC §17). L'ordre d'une liste
  # est `position, created_at` — NULLS LAST. La PREMIÈRE insertion renumérote la
  # liste par ordre de création, puis décale ce qui suit le repère. L'ajout au
  # pied ne positionne que si la liste est déjà numérotée : poser une position
  # sur une liste de NULLs enverrait la nouvelle tâche EN TÊTE.
  def self.insertion_position(list, after: nil, at_top: false)
    siblings = list.children.where(recordable_type: "Todo")
    if after.present?
      landmark = siblings.active.find(after)
      if landmark.position.nil?
        list.number_todo_children!
        landmark.reload
      end
      pos = landmark.position + 1
      siblings.where(position: pos..).update_all("position = position + 1")
      pos
    elsif at_top.present?
      # T-l — née EN TÊTE : tout le monde recule d'un cran, la nouvelle prend 0.
      siblings.active.where(position: nil).exists? && list.number_todo_children!
      siblings.where.not(position: nil).update_all("position = position + 1")
      0
    elsif (max = siblings.maximum(:position))
      max + 1
    end
  end

  # ISC-896 — une sous-tâche naît avec sa PERSONNE et sa DATE. Les trois tableaux
  # sont ALIGNÉS PAR INDEX : le zip se fait AVANT d'écarter les lignes vides —
  # écarter d'abord décalerait tout ce qui suit, et une tâche partirait chez
  # quelqu'un d'autre en silence. Le bornage aux membres vit sur `Assigning`.
  def self.compose_subtasks(parent, titles, creator:, assignee_ids: nil, due_ons: nil)
    people = Array(assignee_ids)
    dates = Array(due_ons)
    rows = Array(titles).each_with_index.filter_map do |raw, i|
      title = raw.to_s.squish
      [ title, people[i].presence, dates[i].presence ] if title.present?
    end

    rows.each_with_index do |(title, assigned_id, due_on), position|
      recording = Recording.compose!(bucket: parent.bucket, creator: creator, parent: parent,
                                     recordable: Todo.new(due_on: due_on), title: title, position: position)
      recording.recordable.assignee_ids = [ assigned_id ] if assigned_id
    end
  end

  # Les sous-tâches DÉJÀ LÀ, éditées depuis le formulaire de leur tâche
  # (2026-08-28) : `{ "<id>" => { title:, completed: "1"|"0", trash: "1" } }`.
  # Bornées aux ENFANTS de la tâche : un id forgé ne correspond à rien. Le
  # retrait passe par `trash!` (corbeille récupérable).
  def self.apply_subtask_edits(parent, edits, actor:)
    return if edits.blank?

    scoped = parent.children.where(recordable_type: "Todo").index_by { |r| r.id.to_s }
    raw_hash(edits).each do |id, attrs|
      attrs = raw_hash(attrs).with_indifferent_access
      sub = scoped[id.to_s] or next
      next sub.trash! if attrs[:trash].to_s == "1"

      title = attrs[:title].to_s.squish
      sub.update!(title: title) if title.present? && title != sub.title
      todo = sub.recordable
      next unless attrs.key?(:completed)

      wanted = attrs[:completed].to_s == "1"
      if wanted && !todo.completed?
        todo.complete!(by: actor)
      elsif !wanted && todo.completed?
        todo.reopen!
      end
    end
  end

  # #601 — la règle de récurrence. Poser une règle promeut en série, la retirer
  # ("none") arrête la série, la changer re-génère les occurrences futures. Une
  # occurrence ne porte pas de règle.
  def self.apply_recurrence(todo, attrs)
    return unless attrs.key?(:recurrence)
    return if todo.instance?

    rule = TodoSeries.recurrence_attributes(
      recurrence: attrs[:recurrence], due_on: todo.due_on,
      recurrence_until: attrs.key?(:recurrence_until) ? attrs[:recurrence_until] : todo.recurrence_until
    )

    if rule[:recurrence] == "none"
      TodoSeries.new(todo).stop! if todo.series?
      return
    end

    todo.update!(**rule)
    TodoSeries.new(todo).requeue!
  end

  # Un hash imbriqué venu d'un formulaire ou d'un corps JSON : ses clés sont des
  # ids, impossibles à lister dans un `permit` — seules les clés connues
  # (title, completed, trash) en sont lues ensuite.
  def self.raw_hash(value)
    value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
  end
  private_class_method :raw_hash
end
