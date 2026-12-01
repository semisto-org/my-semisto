# v2 : l'onglet « Tâches » d'un projet, c'est-à-dire son todoset : les tâches
# libres, puis les listes dans l'ordre v1, leurs groupes, leurs tâches.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout parmi ceux qu'on peut OUVRIR dans un de ses hubs
#     (`Project.openable_by`, la porte de `todosets#show`) ; un hub dont on
#     n'est pas membre, une session Academy fermée : introuvable ;
#   · « lecture seule » = `Project#read_only_for?`, la garde du modèle que
#     l'écran v1 lit aussi (`lecture_seule?`) ; l'écran v2 y ajoute l'archivé,
#     sans toucher à l'API ;
#   · la matière vient de `TodosetBoard`, la même que l'écran v1 (ordre des
#     listes, tâches libres, listes terminées, décomptes groupés).
# Les gestes (cocher, ajouter) passent par les portes existantes de l'API,
# avec le hub du projet en X-Hub-Id.
class TachesDuProjet
  attr_reader :user, :projet

  # Le projet `id`, s'il est ouvrable par `user` dans un de ses hubs ; sinon nil.
  def self.trouver(user, id)
    hub_ids = user.memberships.pluck(:hub_id)
    projet = Project.where(hub_id: hub_ids).find_by(id: id)
    projet if projet && Project.openable_by(user, projet.hub).exists?(id: projet.id)
  end

  def initialize(user, projet)
    @user = user
    @projet = projet
  end

  # L'outil Tâches du projet, s'il est installé, actif, et offert par le hub.
  def todoset
    return @todoset if defined?(@todoset)

    outil = projet.tools.enabled.find_by(kind: "todoset")
    @todoset = outil && Tool.hub_offers?("todoset", projet.hub) ? outil.root_recording : nil
    @todoset = nil if @todoset && @todoset.status != "active"
    @todoset
  end

  def as_json(*)
    {
      date: Date.current.iso8601,
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived",
        read_only: projet.read_only_for?(user) || projet.status == "archived",
        outils: outils
      },
      todoset: todoset && tableau
    }
  end

  private

  # Les onglets voisins s'ouvrent dans la v1, par la racine de leur outil.
  def outils
    racines = projet.tools.visible(projet.hub).where(kind: %w[message_board vault]).includes(:root_recording)
    racines.to_h { |t| [ t.kind == "vault" ? :documents : :messages, t.root_recording&.id ] }
  end

  def tableau
    board = TodosetBoard.new(todoset)
    listes = board.lists.to_a
    groupes = Recording.where(recordable_type: "TodoGroup", parent_id: listes.map(&:id)).active
                       .order(:position, :created_at).group_by(&:parent_id)
    conteneurs = listes.map(&:id) + groupes.values.flatten.map(&:id)
    taches = Recording.where(recordable_type: "Todo", parent_id: conteneurs).active
                      .order(:position, :created_at).includes(recordable: :assignees).group_by(&:parent_id)
    libres = (board.loose_todos + board.loose_done)
    ActiveRecord::Associations::Preloader.new(records: libres, associations: { recordable: :assignees }).call
    @sous_taches = board.subtask_counts
    @commentaires = board.comment_counts

    {
      id: todoset.id,
      title: todoset.title,
      libres: {
        list_id: board.loose_list&.id,
        taches: board.loose_todos.map { ligne(_1) },
        terminees: board.loose_done.map { ligne(_1) }
      },
      listes: listes.map { |l| liste(l, groupes.fetch(l.id, []), taches, board.completed_list_ids.include?(l.id)) }
    }
  end

  def liste(recording, groupes, taches, terminee)
    toutes = taches.fetch(recording.id, []) + groupes.flat_map { taches.fetch(_1.id, []) }
    en_cours = ->(ts) { ts.reject { _1.recordable.completed? } }
    {
      id: recording.id,
      title: recording.title,
      description: recording.recordable.description.to_plain_text.to_s.squish.presence,
      terminee: terminee,
      taches: en_cours.call(taches.fetch(recording.id, [])).map { ligne(_1) },
      groupes: groupes.map { |g| { id: g.id, title: g.title, taches: en_cours.call(taches.fetch(g.id, [])).map { ligne(_1) } } },
      # Comme la v1 : les accomplies de toute la liste (groupes compris), sous le pli.
      terminees: toutes.select { _1.recordable.completed? }.map { ligne(_1) }
    }
  end

  def ligne(recording)
    todo = recording.recordable
    st = @sous_taches[recording.id]
    {
      id: recording.id,
      title: recording.title,
      completed: todo.completed?,
      due_on: todo.due_on&.iso8601,
      # Une série (récurrence) ne se coche pas : ce sont ses occurrences qui se cochent.
      completable: !todo.series?,
      recurrente: todo.series? || todo.instance?,
      assignees: todo.assignees.map { |u| { id: u.id, name: u.display_name } },
      sous_taches: st && { total: st[:total], done: st[:done] },
      commentaires: @commentaires.fetch(recording.id, 0)
    }
  end
end
