# LA MATIÈRE D'UN ÉCRAN TÂCHES (2026-10-28) — ce que `todosets#show` calculait
# dans son action, sorti ici parce qu'un second écran rend désormais les mêmes
# listes : Academy › Tâches, qui empile les outils Tâches du projet du pôle et
# des sessions. Deux calculs de la même chose auraient divergé au premier
# changement (une liste terminée repliée ici, dépliée là).
#
# Le rendu reste `todosets/_lists`, qui lit des variables d'instance : la
# vue appelante les pose depuis ce tableau (`assign_to`), une fois par outil.
#
# `only_ids` — un filtre de TÂCHES supplémentaire, sans texte : Academy s'en sert
# pour « Les miennes ». Il se comporte comme « Filtrer… » (une liste sans tâche
# retenue disparaît), à ceci près qu'un titre de liste ne la sauve pas.
class TodosetBoard
  attr_reader :todoset, :lists, :q, :matching_todo_ids, :matching_list_ids, :bulk_targets,
              :completed_list_ids, :show_completed_lists, :members, :loose_list, :loose_todos,
              :loose_done, :comment_counts, :subtask_counts, :only_ids

  def initialize(todoset, q: nil, show_completed_lists: false, only_ids: nil, user: Current.user)
    @todoset = todoset
    @user = user
    @q = q
    @only_ids = only_ids
    @show_completed_lists = show_completed_lists
    load!
  end

  # Le filtre en vigueur sur les tâches (texte ET/OU « les miennes »), nil sans filtre.
  def todo_filter
    return @todo_filter if defined?(@todo_filter)

    @todo_filter = if @q && @only_ids then @matching_todo_ids & @only_ids
    else @q ? @matching_todo_ids : @only_ids
    end
  end

  # Une liste trouvée par son TITRE reste entière — mais seulement sous le filtre
  # texte : « Les miennes » ne retient que des tâches.
  def whole_list_ids
    @q && @only_ids.nil? ? @matching_list_ids : Set.new
  end

  # Rien à montrer : ni liste, ni tâche libre (après filtre).
  def empty?
    lists.empty? && loose_todos.empty? && loose_done.empty?
  end

  # Les tâches qu'un filtre « les miennes » retient, dans tout l'outil.
  def any_filtered_todo?
    return true unless todo_filter

    loose_todos.any? || loose_done.any? ||
      lists.any? { |l| l.list_todos.active.where(id: todo_filter.to_a).exists? }
  end

  # Les variables que lisent `todosets/_lists` et ses partiels de ligne.
  IVARS = %i[todoset lists q matching_todo_ids matching_list_ids bulk_targets completed_list_ids
             show_completed_lists members loose_list loose_todos loose_done comment_counts
             subtask_counts].freeze

  def assign_to(view)
    IVARS.each { |name| view.instance_variable_set("@#{name}", public_send(name)) }
    view.instance_variable_set(:@todo_filter, todo_filter)
    view.instance_variable_set(:@whole_list_ids, whole_list_ids)
    view.instance_variable_set(:@display, "list")
  end

  private

  def load!
    # #647 — `position, created_at` : NULLS LAST natif Postgres, le précédent des
    # tâches (T-f). Aucune liste n'a de position tant qu'aucun déplacement n'en a
    # posé une — l'ordre reste alors EXACTEMENT celui de la création.
    # ISC-598 — la todolist SYSTÈME des tâches libres ne compte pas parmi les
    # listes : elle se rend en bloc de tête, jamais en liste.
    @lists = @todoset.children.where(recordable_type: "Todolist").without_loose_todolist
                     .active.order(:position, :created_at)
    # Hors projet, une liste peut être réservée à des groupes (`TodolistGroupGrant`).
    @lists = LibraryAccess.without_closed(@lists, @user) if @todoset.bucket.is_a?(Library)
    # « Filter… » de Basecamp, présent sur chacun de leurs écrans de liste. Sur une
    # structure imbriquée il ne suffit pas de filtrer les tâches : une liste dont le
    # TITRE correspond reste entière (on cherchait la liste, pas une de ses lignes),
    # et une liste sans aucune correspondance disparaît — sinon filtrer laisse une
    # colonne d'en-têtes vides qui ne dit rien.
    @matching_todo_ids = Recording.search(@q).pluck(:id).to_set if @q
    @matching_list_ids = Recording.search(@q).where(id: @lists.map(&:id)).pluck(:id).to_set if @q
    # #791 — les conteneurs vers lesquels un lot peut être déplacé.
    # La todolist SYSTÈME des tâches libres est exclue : elle n'est pas une liste
    # à l'écran, et l'offrir comme destination aurait donné un endroit où ranger
    # des tâches sans pouvoir les y retrouver comme liste.
    @bulk_targets = @todoset.bucket.recordings.active
                            .where(recordable_type: Recording::TODO_CONTAINER_TYPES)
                            .where(parent_id: [ @todoset.id ] + @lists.map(&:id))
                            .where("recordings.recordable_type <> 'Todolist' OR recordings.id IN (?)", @lists.map(&:id).presence || [ 0 ])
                            .without_loose_todolist
                            .order(:position, :created_at)
    @completed_list_ids = completed_list_ids_of(@lists)
    @members = @todoset.bucket.assignable_users # 1077 + 2026-10-31 (tout le hub sur un projet ouvert) — picker d'assignés à la création
    # ISC-598 — les tâches LIBRES, servies au bloc de tête : filtrées comme les
    # autres, accomplies sous leur propre pli.
    @loose_list = @todoset.loose_todolist
    free = @loose_list ? @loose_list.direct_todos.to_a : []
    free = free.select { |t| todo_filter.include?(t.id) } if todo_filter
    @loose_done  = free.select { |t| t.recordable.completed? }
    @loose_todos = free - @loose_done
    # T-i / T-j — les pastilles de chaque ligne (commentaires, « ✔ fait/total ») :
    # UN décompte groupé pour tout l'écran, jamais un COUNT par ligne. #649 — les
    # tâches d'une liste vivent sous ELLE ou sous l'un de ses GROUPES.
    # Les conteneurs (listes et leurs groupes) en UNE requête groupée, pas un
    # `todo_parent_ids` par liste : même ensemble, sans N+1 sur 60 listes.
    ids_lists = @lists.map(&:id)
    containers = ids_lists + Recording.where(recordable_type: "TodoGroup", parent_id: ids_lists).pluck(:id)
    todos_scope = Recording.active.where(recordable_type: "Todo",
                                         parent_id: containers + [ @loose_list&.id ].compact)
    @comment_counts = Recording.comment_counts_for(todos_scope.select(:id))
    @subtask_counts = Recording.subtask_counts_for(todos_scope.select(:id))
  end

  # #792 — « Terminée » = elle a des tâches ET toutes sont cochées. Une liste VIDE
  # n'est pas terminée — rien n'y a été fait, et la masquer ferait disparaître
  # celle qu'on vient de créer avant d'avoir pu la remplir.
  #
  # Compté en DEUX requêtes groupées et non par liste : `list_todos` traverse
  # les groupes, donc une boucle aurait posé deux requêtes PAR liste.
  def completed_list_ids_of(lists)
    ids_lists = lists.map(&:id)
    container_to_list = ids_lists.index_with { |id| id }
    Recording.where(recordable_type: "TodoGroup", parent_id: ids_lists).pluck(:id, :parent_id)
             .each { |group_id, list_id| container_to_list[group_id] = list_id }

    tasks = Recording.active.where(recordable_type: "Todo", parent_id: container_to_list.keys)
                      .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
                      .pluck(:parent_id, "todos.completed")

    totals = Hash.new(0)
    done = Hash.new(0)
    tasks.each do |parent_id, completed|
      list_id = container_to_list[parent_id]
      totals[list_id] += 1
      done[list_id] += 1 if completed
    end
    totals.select { |list_id, total| total.positive? && done[list_id] == total }.keys.to_set
  end
end
