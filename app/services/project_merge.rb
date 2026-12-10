# Fusionner un projet en double dans un autre, puis archiver la source.
#
# Michael, 2026-10-28 : « Tout ce qui est dans le projet 77 doit être transmis
# au projet 5 puis on archive 77 », et huit autres paires du même genre (les
# cercles de l'ancienne app, doublés par les guildes créées à la bascule).
#
# ── CE QUI VOYAGE ──────────────────────────────────────────────────────────
#   · le CONTENU de chaque outil, versé dans l'outil du même type de la cible
#     (le premier dans l'ordre du dock) : listes et tâches (par le déplacement
#     d'outil To-dos déjà éprouvé, ISC-889), messages, documents et fichiers,
#     événements (séries et occurrences ensemble), colonnes et cartes ;
#   · un outil que la cible n'a pas voyage ENTIER, racine comprise ;
#   · le Chat : ses lignes rejoignent le salon de la cible quand elle n'en a
#     qu'un, sinon le salon part entier et prend le nom de la source ;
#   · les recordings sans outil (timesheets…) ;
#   · le journal d'activité, les catégories de messages, les membres directs et
#     les groupes liés, l'imputation financière (dépenses, recettes, leurs
#     ventilations, subsides).
#
# ── CE QUI RESTE ───────────────────────────────────────────────────────────
# Les RACINES vides des outils versés (un projet garde ses ancres), la liste
# système des tâches libres, les colonnes système vidées d'un tableau, l'aiguille
# de santé et les réglages propres au projet. La source est ensuite ARCHIVÉE,
# pas jetée : elle reste consultable et restaurable.
#
# ── LA PREUVE ──────────────────────────────────────────────────────────────
# Comme #880 : on compte avant, on compte après, et une source qui garde du
# contenu fait LEVER la transaction entière. `dry_run: true` joue tout puis
# annule, et rend le même bilan : c'est l'inventaire avant d'agir.
class ProjectMerge
  Error = Class.new(StandardError)

  Result = Struct.new(:source, :target, :moved, :adopted_tools, :chat_lines, :members, :groups,
                      :events, :finance, :leftovers, :archived, :dry_run, keyword_init: true) do
    def as_json(*)
      { source: { id: source.id, name: source.name }, target: { id: target.id, name: target.name },
        moved: moved, adopted_tools: adopted_tools, chat_lines: chat_lines, members: members,
        groups: groups, events: events, finance: finance, leftovers: leftovers,
        archived: archived, dry_run: dry_run }
    end
  end

  def initialize(source:, target:, actor:, archive: true)
    @source = source
    @target = target
    @actor = actor
    @archive = archive
  end

  def call(dry_run: false)
    verify!
    result = nil
    ActiveRecord::Base.transaction do
      result = merge!
      result.dry_run = dry_run
      raise ActiveRecord::Rollback if dry_run
    end
    result
  end

  private

  attr_reader :source, :target, :actor

  def verify!
    raise Error, "same_project" if source.id == target.id
    raise Error, "other_hub" if source.hub_id != target.hub_id
    raise Project::HqProtege if source.hq?
    raise Project::BuilderProtege if source.builder?
    raise Error, "target_not_active" unless target.status == "active"
  end

  def merge!
    before = content_counts(source)
    @adopted = []
    @chat_lines = 0

    # Membres et groupes d'abord : le déplacement d'une liste ou d'une tâche
    # (`move_to_project!`) retire les assignés que le projet d'arrivée ne voit
    # pas. Verser les membres APRÈS retirerait en silence l'assignation de ceux
    # de la source dans une cible sur invitation.
    members = merge_members!
    groups = merge_groups!

    source.tools.ordered.to_a.each { |tool| merge_tool!(tool) }
    move_loose_recordings!
    events = Event.where(bucket_id: source.id).update_all(bucket_id: target.id)
    merge_message_categories!
    finance = move_finance!
    target.update!(time_tracking_enabled: true) if !target.time_tracking_enabled? &&
                                                  target.recordings.where(recordable_type: "Timesheet").exists?

    leftovers = content_counts(source)
    raise Error, "leftovers: #{leftovers.inspect}" if leftovers.any? ||
                                                      CampfireLine.where(campfire_id: source_campfire_ids).exists?

    Event.create!(bucket: target, target: source, actor: actor, action: "project_merged",
                  details: { from_project_id: source.id, from_project: source.name })
    archived = @archive && source.status == "active"
    source.archive! if archived

    Result.new(source: source, target: target, moved: before, adopted_tools: @adopted,
               chat_lines: @chat_lines, members: members, groups: groups, events: events,
               finance: finance, leftovers: leftovers, archived: archived)
  end

  # ── Les outils ─────────────────────────────────────────────────────────

  def merge_tool!(tool)
    root = tool.root_recording
    if root.nil?
      adopt_tool!(tool) if tool.url.present? && !target.tools.exists?(kind: tool.kind, url: tool.url)
      return
    end
    return unless content?(tool, root)

    same = target.tools.where(kind: tool.kind).ordered.to_a.select(&:root_recording)
    if same.empty? || (tool.kind == "campfire" && same.size > 1)
      adopt_tool!(tool)
      return
    end

    landing_tool = same.first
    landing_tool.update!(enabled: true) unless landing_tool.enabled
    landing = landing_tool.root_recording
    case tool.kind
    when "todoset"    then merge_todoset!(root, landing)
    when "card_table" then merge_card_table!(root, landing)
    when "campfire"   then merge_campfire!(root, landing)
    else root.children.to_a.each { |child| move_under!(child, landing) }
    end
  end

  def content?(tool, root)
    return CampfireLine.where(campfire_id: root.recordable_id).exists? if tool.kind == "campfire"
    return root.children.where(recordable_type: "CardColumn").any? { |c| c.children.exists? } if tool.kind == "card_table"

    root.children.exists?
  end

  # L'outil part entier : l'instance du dock et toute sa descendance.
  def adopt_tool!(tool)
    name = tool.name.presence
    name ||= source.name if tool.kind == "campfire" && target.tools.exists?(kind: "campfire")
    tool.update!(project: target, name: name, column: 0,
                 position: (target.tools.maximum(:position) || -1) + 1)
    tool.root_recording&.reassign_bucket_to!(target)
    @adopted << { kind: tool.kind, name: tool.name }
  end

  def merge_todoset!(root, landing)
    # Le geste éprouvé d'abord (listes actives, tâches libres actives), puis ce
    # qu'il laisse à dessein : listes archivées ou à la corbeille, tâches libres
    # terminées ou rangées. `move_tool_contents_to!` atterrit dans le premier
    # To-dos que `find_by` rend : on le lui désigne en mettant le nôtre devant.
    root.move_tool_contents_to!(target, actor: actor) if target.tools.find_by(kind: "todoset")&.root_recording_id == landing.id
    loose = root.loose_todolist
    root.children.where.not(id: loose&.id).where(bucket_id: source.id).to_a.each { |c| move_under!(c, landing) }
    return unless loose

    rest = loose.children.where(bucket_id: source.id).to_a
    return if rest.empty?

    accueil = landing.loose_todolist!(creator: actor)
    rest.each { |c| move_under!(c, accueil) }
  end

  def merge_card_table!(root, landing)
    columns = landing.children.where(recordable_type: "CardColumn").includes(:recordable).to_a
    # Dans l'ordre du tableau fusionné : ses colonnes de travail arrivent à la
    # suite dans le même ordre (sans ORDER BY, celui du tas de PostgreSQL).
    root.children.where(recordable_type: "CardColumn").order(:position, :created_at).includes(:recordable).to_a.each do |column|
      twin = column.recordable.system? && columns.detect { |c| c.recordable.kind == column.recordable.kind }
      if twin
        column.children.to_a.each { |card| move_under!(card, twin) }
      else
        move_under!(column, landing, position: (columns.map(&:position).compact.max || -1) + 1)
        columns << column
      end
    end
  end

  def merge_campfire!(root, landing)
    @chat_lines += CampfireLine.where(campfire_id: root.recordable_id).update_all(campfire_id: landing.recordable_id)
  end

  def move_under!(child, landing, position: nil)
    position ||= landing.landing_position_for(child.recordable_type)
    child.reassign_bucket_to!(target)
    child.update_columns({ parent_id: landing.id }.merge(position ? { position: position } : {}))
  end

  # Ce qui vit dans le projet sans outil : timesheets, et toute racine qu'aucun
  # outil ne tient plus.
  def move_loose_recordings!
    source.recordings.where(parent_id: nil).where.not(id: source_root_ids).to_a.each do |rec|
      rec.reassign_bucket_to!(target)
    end
  end

  # ── Le reste du projet ─────────────────────────────────────────────────

  def merge_message_categories!
    MessageCategory.where(bucket_id: source.id).to_a.each do |category|
      twin = MessageCategory.find_by(bucket_id: target.id, name: category.name)
      if twin
        Message.where(message_category_id: category.id).update_all(message_category_id: twin.id)
        category.destroy!
      else
        category.update_columns(bucket_id: target.id)
      end
    end
  end

  # C0: the role travels with the person. Someone in both projects keeps the
  # higher of the two roles (admin over member).
  def merge_members!
    present = target.project_memberships.index_by(&:user_id)
    source.project_memberships.where(role: "admin").where(user_id: present.keys).find_each do |m|
      present[m.user_id].update!(role: "admin") unless present[m.user_id].admin?
    end
    source.project_memberships.where(direct: true).where.not(user_id: present.keys).to_a.count do |m|
      target.project_memberships.create!(user_id: m.user_id, notify: m.notify, role: m.role)
    end
  end

  def merge_groups!
    present = target.project_groups.pluck(:group_id)
    source.project_groups.where.not(group_id: present).to_a.count do |link|
      target.project_groups.create!(group_id: link.group_id)
    end
  end

  def move_finance!
    { expenses: Expense, expense_allocations: ExpenseAllocation, revenues: Revenue,
      revenue_allocations: RevenueAllocation, subsidies: Subsidy }.transform_values do |model|
      model.where(project_id: source.id).update_all(project_id: target.id)
    end
  end

  # ── Décomptes ──────────────────────────────────────────────────────────

  def source_root_ids = source.tools.where.not(root_recording_id: nil).pluck(:root_recording_id)

  def source_campfire_ids
    Recording.where(id: source_root_ids, recordable_type: "Campfire").pluck(:recordable_id)
  end

  # Le contenu d'un projet, par type : tout sauf les racines d'outils et les
  # conteneurs VIDES (listes, colonnes). Une fusion en laisse derrière elle à
  # dessein (la liste des tâches libres, les colonnes système d'un tableau
  # versé, celles d'un outil resté vide) ; ce ne sont pas du contenu perdu.
  def content_counts(project)
    roots = project.tools.where.not(root_recording_id: nil).pluck(:root_recording_id)
    scope = project.recordings.where.not(id: roots)
    parents = Recording.where(bucket_id: project.id).where.not(parent_id: nil).select(:parent_id)
    shells = scope.where(recordable_type: %w[Todolist CardColumn]).where.not(id: parents)
    scope.where.not(id: shells.select(:id)).group(:recordable_type).count
  end
end
