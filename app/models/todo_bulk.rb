# #791 — les gestes GROUPÉS sur une sélection de tâches d'un todoset.
#
# Aucun geste n'est réinventé : chacun appelle le MÊME appel que sa version
# unitaire (`move_to_list!`, `archive_with_children!`, `trash!`, les mêmes
# écritures d'assignation). Une version groupée qui oublierait une garde serait
# une porte dérobée sur les règles de l'outil.
#
# Vivait dans `TodosController#bulk` ; parité interface ↔ API (2026-10-05) :
# l'écran et le jeton appellent cet objet, et ne gardent que leur réponse.
class TodoBulk
  ACTIONS = %w[assign due shift move archive trash].freeze

  attr_reader :absents

  # `selection` : les recordings Todo déjà relus dans la portée de qui demande
  # et bornés au todoset (l'appelant le fait — c'est SA portée).
  def initialize(selection:, actor:)
    @selection = selection
    @actor = actor
    @absents = []
  end

  # Renvoie le nombre de tâches réellement touchées. `options` : assignee_ids,
  # due_on, days, target (un conteneur DÉJÀ résolu par l'appelant).
  def call(op, **options)
    case op
    when "assign"  then assign(options[:assignee_ids])
    when "due"     then due(options[:due_on])
    when "shift"   then shift(options[:days])
    when "move"    then move(options[:target])
    when "archive" then @selection.count { |todo| todo.archive_with_children! && journaliser(todo, "archived") }
    when "trash"   then @selection.count { |todo| todo.trash! && journaliser(todo, "trashed") }
    else 0
    end
  end

  # La sélection : des tâches ACTIVES, visibles dans `scope`, et du todoset visé.
  def self.selection(scope:, todoset:, ids:)
    scope.where(recordable_type: "Todo", id: Array(ids).reject(&:blank?)).active
         .select { |todo| todo.ancestor_todoset == todoset }
  end

  private

  # Chaque tâche touchée pose SON événement : le fil d'activité doit lire comme
  # si les gestes avaient été faits un par un — c'est la même vérité.
  def journaliser(todo, action)
    todo.record_event!(actor: @actor, action: action)
    true
  end

  def assign(ids)
    ids = Array(ids).reject(&:blank?).map(&:to_i)
    return 0 if ids.empty?

    # Borné AVANT toute écriture (`NotProjectMembers`) : un assigné déjà présent
    # reste accepté, un intrus fait tout refuser, sans assignation partielle.
    @selection.each do |todo|
      TodoComposer.borner_assignes!(todo.bucket, ids, deja: todo.recordable.assignee_ids)
    end

    @selection.count do |todo|
      todo.recordable.assignee_ids = ids
      @absents |= TodoComposer.absent_assignees(todo.recordable)
      journaliser(todo, "updated")
    end
  end

  def due(value)
    date = Date.parse(value.to_s) rescue nil
    return 0 if date.nil?

    @selection.count { |todo| todo.recordable.update(due_on: date) && journaliser(todo, "updated") }
  end

  # LE geste de l'issue : décaler de N jours.
  # Une tâche SANS échéance n'est pas touchée — lui en inventer une serait
  # décider à la place de quelqu'un.
  def shift(days)
    days_list = days.to_i
    return 0 if days_list.zero?

    @selection.count do |todo|
      t = todo.recordable
      next false if t.due_on.blank?

      t.update(due_on: t.due_on + days_list.days) && journaliser(todo, "updated")
    end
  end

  def move(target)
    return 0 if target.nil?

    @selection.reject { |todo| todo.parent_id == target.id }
              .count { |todo| todo.move_to_list!(target, actor: @actor) && journaliser(todo, "updated") }
  end
end
