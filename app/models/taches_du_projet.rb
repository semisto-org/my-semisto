# v2 : l'onglet « Tâches » d'un projet, c'est-à-dire son todoset : les tâches
# libres, puis les listes dans l'ordre v1, leurs groupes, leurs tâches.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout parmi ceux qu'on peut OUVRIR dans un de ses hubs
#     (`Project.openable_by`, la porte de `todosets#show`) ; un hub dont on
#     n'est pas membre, une session Academy fermée : introuvable ;
#   · « lecture seule » = `Project#read_only_for?`, la garde du modèle que
#     l'écran v1 lit aussi (`lecture_seule?`). Un projet archivé s'écrit
#     toujours, comme en v1 : seul son salon se fige (2026-10-07) ; `archived`
#     n'est qu'une pastille ;
#   · la matière vient de `TodosetBoard`, la même que l'écran v1 (ordre des
#     listes, tâches libres, listes terminées, décomptes groupés), et le dépli
#     des listes terminées est la préférence retenue par l'écran v1 (#792).
# Les gestes (cocher, ajouter) passent par les portes existantes de l'API,
# avec le hub du projet en X-Hub-Id.
class TachesDuProjet
  # Ce que chaque ligne lit de sa tâche, chargé une fois pour tout l'onglet.
  PRECHARGE = [ :assignees, :rich_text_notes, { series_parent: :recording } ].freeze

  attr_reader :user, :projet

  # Le projet `id`, s'il est ouvrable par `user` dans un de ses hubs ; sinon nil.
  def self.trouver(user, id)
    hub_ids = user.memberships.pluck(:hub_id)
    projet = Project.where(hub_id: hub_ids).find_by(id: id)
    projet if projet && Project.openable_by(user, projet.hub).exists?(id: projet.id)
  end

  # `q` : le « Filtrer… » de la v1 (`TodosetBoard`), un filtre de VUE (le titre ET le corps des tâches, accents
  # ignorés) : une liste dont le TITRE correspond reste entière, une liste sans correspondance disparaît.
  # `gestes: false` : l'appelant n'offre ni abonnement à l'outil ni gestes groupés (la lentille Academy › Tâches, comme la v1) ;
  # `abonne`, `personnes` et `cibles` ne sont alors pas calculés (faux et vides).
  def initialize(user, projet, q: nil, gestes: true)
    @user = user
    @projet = projet
    @gestes = gestes
    @q = q.is_a?(String) ? q.strip.presence : nil
  end

  # L'outil Tâches du projet, s'il est installé, actif, et offert par le hub.
  def todoset
    return @todoset if defined?(@todoset)
    # « Tâches » du collectif : le todoset hors projet du seau `Library`.
    return @todoset = projet.ensure_todoset!(user) if collectif?

    # Le premier outil Tâches installé (ordre d'id) : sans ordre, PostgreSQL rend l'un ou l'autre.
    outil = projet.tools.enabled.where(kind: "todoset").order(:id).first
    @todoset = outil && Tool.hub_offers?("todoset", projet.hub) ? outil.root_recording : nil
    @todoset = nil if @todoset && @todoset.status != "active"
    @todoset
  end

  # La section « Tâches » du hub (hors projet) plutôt que l'onglet d'un projet.
  def collectif? = projet.is_a?(Library)

  def as_json(*)
    {
      date: Date.current.iso8601,
      projet: {
        id: projet.id, name: (collectif? ? todoset&.title : projet.name), hub_id: projet.hub_id,
        archived: projet.status == "archived",
        read_only: projet.read_only_for?(user),
        collectif: collectif?,
        outils: outils
      },
      todoset: todoset && tableau
    }
  end

  private

  # Les onglets voisins s'ouvrent dans la v1, par la racine de leur outil.
  def outils
    return {} if collectif?

    racines = projet.tools.visible(projet.hub).where(kind: %w[message_board vault]).includes(:root_recording)
    racines.to_h { |t| [ t.kind == "vault" ? :documents : :messages, t.root_recording&.id ] }
  end

  def tableau
    board = TodosetBoard.new(todoset, q: @q)
    @filtre = board.todo_filter
    @entieres = board.whole_list_ids
    listes = board.lists.to_a
    ActiveRecord::Associations::Preloader.new(records: listes, associations: { recordable: :rich_text_description }).call
    groupes = Recording.where(recordable_type: "TodoGroup", parent_id: listes.map(&:id)).active
                       .order(:position, :created_at).group_by(&:parent_id)
    conteneurs = listes.map(&:id) + groupes.values.flatten.map(&:id)
    taches = Recording.where(recordable_type: "Todo", parent_id: conteneurs).active
                      .order(:position, :created_at).includes(recordable: PRECHARGE).group_by(&:parent_id)
    libres = (board.loose_todos + board.loose_done)
    ActiveRecord::Associations::Preloader.new(records: libres, associations: { recordable: PRECHARGE }).call
    @sous_taches = board.subtask_counts
    @commentaires = board.comment_counts

    {
      id: todoset.id,
      title: todoset.title,
      # #792 : « Afficher les listes terminées », retenu par personne et par outil.
      listes_terminees_affichees: user.view_preference("todoset:#{todoset.id}:completed_lists") == "1",
      # Le filtre en vigueur (v1 : sous un filtre, les listes terminées ne se replient plus, la recherche l'emporte).
      filtre: @q,
      # « Me notifier quand des tâches sont ajoutées » (v1 ISC-890) : l'abonnement de la personne à l'OUTIL.
      abonne: @gestes && todoset.subscribed?(user),
      # Les gestes groupés (v1 #791), pour qui écrit : les personnes à assigner (`assignable_users`, comme `members` de la v1)
      # et les conteneurs où ranger un lot (listes et groupes, jamais la liste système des tâches libres).
      personnes: personnes,
      cibles: cibles(board, listes),
      # « Déplacer… » du ••• de la page (v1 `todosets#move`, ISC-889) : les projets
      # où l'on écrit, le même choix que `gestures` de la spine. Vide en lecture seule.
      destinations: destinations,
      libres: {
        list_id: board.loose_list&.id,
        taches: board.loose_todos.map { ligne(_1) },
        terminees: board.loose_done.map { ligne(_1) }
      },
      listes: listes.filter_map { |l| liste(l, groupes.fetch(l.id, []), taches, board.completed_list_ids.include?(l.id)) }
    }
  end

  def personnes
    return [] if !@gestes || projet.read_only_for?(user)

    projet.assignable_users.map { |u| { id: u.id, name: u.display_name } }.sort_by { _1[:name].to_s.downcase }
  end

  def cibles(board, listes)
    return [] if !@gestes || projet.read_only_for?(user)

    titres = listes.to_h { [ _1.id, _1.title ] }
    board.bulk_targets.map do |c|
      { id: c.id, title: c.title, liste: (titres[c.parent_id] if c.parent_id != todoset.id) }
    end
  end

  def destinations
    return [] if collectif? || projet.read_only_for?(user)

    Project.accessible_to(user, projet.hub).where.not(id: projet.id).order(:name)
           .map { |p| { id: p.id, name: p.name, hq: p.hq? } }.sort_by { |d| d[:hq] ? 0 : 1 }
  end

  def liste(recording, groupes, taches, terminee)
    toutes = taches.fetch(recording.id, []) + groupes.flat_map { taches.fetch(_1.id, []) }
    # Sous un filtre (v1 `todosets/_lists`) : seules les tâches retenues, sauf dans une liste trouvée par son titre ;
    # une liste sans aucune tâche retenue (et dont le titre ne correspond pas) disparaît.
    entiere = @filtre.nil? || @entieres.include?(recording.id)
    garde = ->(ts) { entiere ? ts : ts.select { @filtre.include?(_1.id) } }
    return nil unless entiere || garde.call(toutes).any?

    en_cours = ->(ts) { garde.call(ts.reject { _1.recordable.completed? }) }
    dans_groupes = groupes.filter_map do |g|
      ts = en_cours.call(taches.fetch(g.id, []))
      next if !entiere && garde.call(taches.fetch(g.id, [])).empty?

      { id: g.id, title: g.title, taches: ts.map { ligne(_1) } }
    end
    {
      id: recording.id,
      title: recording.title,
      description: recording.recordable.description.to_plain_text.to_s.squish.presence,
      terminee: terminee,
      taches: en_cours.call(taches.fetch(recording.id, [])).map { ligne(_1) },
      groupes: dans_groupes,
      # Comme la v1 : les accomplies de toute la liste (groupes compris), sous le
      # pli, dans l'ordre `position, created_at` de la liste entière (NULLS LAST).
      terminees: garde.call(toutes).select { _1.recordable.completed? }
                       .sort_by { [ _1.position.nil? ? 1 : 0, _1.position.to_i, _1.created_at ] }
                       .map { ligne(_1) }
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
      recurrence: recurrence(todo),
      assignees: todo.assignees.map { |u| { id: u.id, name: u.display_name } },
      sous_taches: st && { total: st[:total], done: st[:done] },
      commentaires: @commentaires.fetch(recording.id, 0),
      notes: todo.notes.present?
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
