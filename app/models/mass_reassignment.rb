# Réassigner en bloc le travail d'une personne — leur « Reassign someone's
# to-dos », mot pour mot : « Reassign all of someone's to-dos to another person,
# remove all of their tasks, or add additional assignees to all of someone's
# to-dos. Use this when a coworker leaves or joins. »
#
# Chez nous le besoin est le même et plus fréquent : quelqu'un quitte
# l'association, et son travail reste à son nom dans quinze projets. Il fallait
# ouvrir chaque tâche, une par une.
#
# Le geste vit ici, pas dans le contrôleur : c'est une règle de la spine, et
# l'API polymorphe pourrait sinon la contourner (leçon « spine invariants need
# model-level enforcement »).
class MassReassignment
  ACTIONS = %w[reassign unassign add].freeze

  # Les deux porteurs d'assignation de la spine. Une probe vérifie qu'aucun
  # troisième n'apparaisse sans être traité ici.
  ASSIGNABLE = {
    "Todo" => { model: Todo, join: TodoAssignment, key: :todo_id },
    "Card" => { model: Card, join: CardAssignment, key: :card_id }
  }.freeze

  attr_reader :hub, :person, :project, :action, :target, :actor

  def initialize(hub:, person:, action:, actor:, project: nil, target: nil)
    @hub = hub
    @person = person
    @project = project
    @action = action.to_s
    @target = target
    @actor = actor
  end

  def valid?
    return false unless ACTIONS.include?(action)
    return false unless person && hub.users.exists?(id: person.id)
    return false if project && project.hub_id != hub.id
    # Réassigner ou ajouter DEMANDE quelqu'un ; sans lui, le geste ne veut rien
    # dire — et laisserait la tâche sans personne, ce qui est l'autre action.
    return false if %w[reassign add].include?(action) && !(target && hub.users.exists?(id: target.id))
    return false if action == "reassign" && target == person

    true
  end

  # Ce que le geste TOUCHERAIT — compté avant d'agir. Un écran qui écrit « 43
  # tâches » avant de valider est la seule protection contre un clic de trop sur
  # une action qui ne se rejoue pas.
  def counts
    ASSIGNABLE.transform_values { |spec| scope_for(spec).count }
  end

  def total = counts.values.sum

  # Applique et renvoie le nombre de lignes réellement changées, par type.
  def apply!
    raise ArgumentError, "réassignation invalide" unless valid?

    ASSIGNABLE.each_with_object({}) do |(name, spec), keys|
      ids = scope_for(spec).pluck(:id)
      keys[name] = ids.empty? ? 0 : apply_to(spec, ids)
    end
  end

  private

  # Les assignations de la personne, bornées au hub et — si demandé — à un seul
  # projet. Le bornage passe par la spine (`Recording`), jamais par la table
  # d'assignation seule : celle-ci ne sait rien du hub, et une réassignation qui
  # déborderait sur un autre hub serait invisible.
  def scope_for(spec)
    recordings = Recording.where(recordable_type: spec[:model].name)
                          .where(bucket_id: buckets.select(:id))
                          .active
    spec[:join].where(user_id: person.id, spec[:key] => spec[:model].where(id: recordings.select(:recordable_id)))
  end

  def buckets
    project ? Project.where(id: project.id) : hub.projects
  end

  def apply_to(spec, ids)
    case action
    when "unassign"
      spec[:join].where(id: ids).delete_all
    when "reassign"
      # Passer le porteur à la place plutôt que créer + détruire : la ligne
      # existante est la même assignation, transmise. Une insertion aveugle
      # violerait l'unicité là où la cible est DÉJÀ assignée — dans ce cas, on
      # retire simplement le doublon.
      already = spec[:join].where(user_id: target.id).pluck(spec[:key])
      duplicates = spec[:join].where(id: ids).where(spec[:key] => already)
      transferable = spec[:join].where(id: ids).where.not(id: duplicates.select(:id))
      n = transferable.update_all(user_id: target.id)
      n + duplicates.delete_all
    when "add"
      # On AJOUTE la cible à côté de la personne, sans rien retirer.
      rows = spec[:join].where(id: ids).pluck(spec[:key])
      already = spec[:join].where(user_id: target.id, spec[:key] => rows).pluck(spec[:key])
      to_create = rows - already
      return 0 if to_create.empty?

      spec[:join].insert_all(to_create.map { |id| { spec[:key] => id, "user_id" => target.id } })
      to_create.size
    end
  end
end
