class SearchController < ApplicationController
  before_action :require_hub

  # Tools facet (ISC-178/182): groups of recordable types presented as "All tools".
  # A facet over the single spine index — never a per-tool search.
  TOOL_FACETS = {
    "messages" => %w[Message],
    "todos" => %w[Todo Todolist Todoset],
    "cards" => %w[Card CardColumn CardTable],
    "files" => %w[Document Upload CloudLink Vault],
    "events" => %w[ScheduleEntry Schedule],
    "checkins" => %w[Question Answer Questionnaire],
    "chats" => %w[Campfire],
    "comments" => %w[Comment]
  }.freeze

  TIME_RANGES = %w[last_12_months all_time].freeze
  SORTS = %w[best_match most_recent].freeze

  def index
    @q = params[:q].to_s.strip

    # L'écran React `/app/recherche` a toutes les facettes de cette page (outil, tri, période, personne,
    # chats, archivés, projets, projet courant) et ses quatre sections. `?ancienne=1`, la prise d'identité
    # et un cadre Turbo gardent la page v1 ; le panneau de saut (`mode=jump`, le ⌘J) reste servi.
    return if params[:mode] != "jump" && !turbo_frame_request? && redirige_ecran_du_hub_vers_react(**parametres_pour_react)

    # Jump-to (ISC-174): the live quick-navigator. Always computed when typing —
    # cheap, scoped to what the user can see, capped small. Rendered as the panel
    # when `mode=jump` (the ⌘J overlay), and alongside results otherwise.
    @jump = @q.present? ? build_jump : empty_jump
    @mode = params[:mode] == "jump" ? "jump" : "results"

    if @mode == "jump"
      # Les personnes trouvées ouvrent leur ping dans la Messagerie : seules
      # celles que je peux pinguer deviennent cliquables.
      @jump_pingable_ids = pingable_users.where(id: @jump[:people].map(&:id)).pluck(:id).to_set
      render :jump, layout: false and return
    end

    # Facets (ISC-178) ----------------------------------------------------
    @sort        = SORTS.include?(params[:sort]) ? params[:sort] : "best_match"
    @time_range  = TIME_RANGES.include?(params[:range]) ? params[:range] : "last_12_months"
    @tool        = TOOL_FACETS.key?(params[:tool]) ? params[:tool] : nil
    @person_id   = params[:person_id].presence
    @hide_chats  = params[:hide_chats] == "1"
    @include_archived = params[:archived] == "1"
    @scope_kind  = params[:scope] == "current" ? "current" : "all" # Shift+Enter vs ⌘+Enter
    @current_project_id = params[:project_id].presence

    # Project chips (ISC-178): "All projects" narrows to one or more chips.
    @project_ids = Array(params[:project_ids]).reject(&:blank?).map(&:to_i)
    @project_ids = [ @current_project_id.to_i ] if @scope_kind == "current" && @current_project_id.present?

    @results = @q.present? ? build_results : Recording.none

    # #801 — les CONVERSATIONS : lignes de chat et messages de ping. Hors spine,
    # donc hors de `@results` — un `Recording` de synthèse aurait menti à tout ce
    # qui lit la spine (corbeille, abonnements, API). Leur propre section.
    @conversations = @q.present? ? build_conversation_results : []

    # Grouped sections for the results view (ISC-176) : projets, contenus, contacts.
    @recordings = @results
    @projects   = @q.present? ? visible_projects.select { |p| p.name.match?(/#{Regexp.escape(@q)}/i) } : []
    @contacts   = if @q.present?
      l = "%#{Contact.sanitize_sql_like(@q)}%"
      Contact.where(hub: current_hub)
             .where("first_name ILIKE :l OR last_name ILIKE :l OR organisation_name ILIKE :l OR email ILIKE :l", l: l)
             .limit(20)
    else
      Contact.none
    end

    # Facet option lists, scoped to the visible spine (no cross-hub leak).
    @facet_projects = visible_projects
    @facet_people   = current_hub.users.par_nom
  end

  helper_method :chemin_recherche

  # Un lien de la page v1 : `?ancienne=1` s'y propage, sinon le premier clic quitterait la v1 demandée.
  def chemin_recherche(options = {})
    search_path(params[:ancienne].present? ? options.merge(ancienne: 1) : options)
  end

  private

  # Les paramètres de la page v1, BORNÉS, dans leurs noms v1 (la table `RedirectionReact` les renomme) : un
  # terme de 200 signes, des valeurs connues, des ids entiers (20 projets au plus). `nil` retire la clé, donc
  # les valeurs par défaut ne voyagent pas. `scope=current` + `project_id` devient la puce de ce projet, comme
  # le fait `index`. Le hub de la session voyage quand on en a plusieurs : la v1 cherchait dans CE hub, l'écran
  # React dans tous les miens, sauf demande contraire.
  def parametres_pour_react
    entier = ->(v) { v.to_s.match?(/\A\d{1,12}\z/) && v.to_i.positive? ? v.to_s : nil }
    ids = if params[:scope] == "current" && entier.(params[:project_id])
      [ params[:project_id].to_s ]
    else
      Array(params[:project_ids]).select { _1.is_a?(String) }.filter_map { entier.(_1) }.uniq.first(RecherchePersonnelle::PROJETS_MAX)
    end
    {
      q: (@q.first(RecherchePersonnelle::Q_MAX).presence if params[:q].is_a?(String)),
      tool: (params[:tool] if TOOL_FACETS.key?(params[:tool].to_s)),
      sort: ("most_recent" if params[:sort] == "most_recent"),
      range: ("all_time" if params[:range] == "all_time"),
      person_id: entier.(params[:person_id]),
      hide_chats: ("1" if params[:hide_chats] == "1"),
      archived: ("1" if params[:archived] == "1"),
      project_ids: ids.presence&.join(","),
      hub: (current_hub.id.to_s if Current.user&.hubs&.many?),
      scope: nil, project_id: nil, mode: nil, ancienne: nil
    }
  end

  def visible_projects
    Project.consultables_en_recherche(Current.user, current_hub).to_a
  end

  def build_results
    scope = Recording.visible_to(Current.user, current_hub).search(@q).preload(:bucket, :creator, :recordable, parent: :recordable)
    scope = @include_archived ? scope.where(status: %w[active archived]) : scope.active
    scope = scope.where(bucket_id: @project_ids) if @project_ids.any?
    scope = scope.where(recordable_type: TOOL_FACETS[@tool]) if @tool
    scope = scope.where(creator_id: @person_id) if @person_id
    scope = scope.without_chats if @hide_chats
    scope = scope.where("recordings.updated_at >= ?", 12.months.ago) if @time_range == "last_12_months"

    scope.search_order(@q, @sort).limit(100)
  end

  # #801 — la recherche dans les conversations (chat + pings).
  #
  # ── PERF : la décision, et pourquoi (AC 4 de l'issue) ───────────────────────
  #
  # Ni projection dans la spine, ni index trigramme sur le corps. Ce qui borne la
  # requête, c'est la VISIBILITÉ — et elle est déjà indexée.
  #
  # 1. PROJECTION REFUSÉE. Un `Recording` par ligne de chat ferait grossir la
  #    spine du contenu le PLUS volumineux de l'app, et tout ce qui la lit
  #    hériterait de lignes que personne n'y a demandées : corbeille,
  #    abonnements, activité, API, et le gate CI qui itère
  #    `Recording.recordable_types`. Le chat est hors-spine par DESSIN (ISA), pas
  #    par oubli.
  #
  # 2. INDEX TRIGRAMME REPORTÉ, et pas par paresse. Le vocabulaire de recherche du
  #    projet est insensible aux accents (`AccentInsensitive`), or `unaccent()` est
  #    STABLE et non IMMUTABLE : Postgres REFUSE de l'indexer. Vérifié plutôt que
  #    supposé — « ERROR: functions in index expression must be marked
  #    IMMUTABLE ». Il faudrait une fonction enveloppe IMMUTABLE, que
  #    `schema_format = :ruby` ne sait PAS écrire dans `schema.rb` : la base de
  #    test ne l'aurait pas, et il faudrait passer tout le projet à
  #    `structure.sql`. Et ce serait indexer la moitié la plus petite : la
  #    recherche de la SPINE (`Recording.search`, tous les messages, docs et
  #    tâches de l'app) est elle aussi un `ILIKE` sans index. Le jour où on indexe,
  #    on indexe les deux, dans une issue qui touche au pipeline de schéma.
  #
  # 3. CE QUI BORNE, C'EST LA VISIBILITÉ. Mes lignes de chat sont bornées par mes
  #    PROJETS (`campfire_id IN (…)`), mes pings par MES conversations
  #    (`ping_conversation_id IN (…)`) — deux clés étrangères indexées, appliquées
  #    AVANT le moindre `ILIKE`, plus un plafond dur. Exactement la stratégie de
  #    la spine, qui filtre par `visible_to` avant de chercher.
  CONVERSATION_LIMIT = 50

  def build_conversation_results
    # « Masquer les chats et les pings » les retire, comme il retire déjà le titre
    # d'un salon de la spine (AC 3).
    return [] if @hide_chats
    # La facette d'outil est une restriction : sous « Messages » ou « Tâches », les
    # conversations n'ont rien à faire. Sous « Chats », elles sont le sujet même.
    return [] if @tool.present? && @tool != "chats"

    # Les pings n'appartiennent à AUCUN projet : restreindre la recherche à des
    # projets, c'est dire « dans ces projets-là », et un ping n'y est pas.
    (chat_line_results + (@project_ids.any? ? [] : ping_message_results))
      .sort_by { |r| -r[:at].to_i }.first(CONVERSATION_LIMIT)
  end

  def chat_line_results
    lignes = CampfireLine.visible_to(Current.user, current_hub).search(@q)
    # Auteur et période sont poussés DANS la requête, pas appliqués après coup :
    # filtrer un ensemble déjà plafonné à 50 perdrait des résultats en silence.
    lignes = lignes.where(creator_id: @person_id) if @person_id
    lignes = lignes.where("campfire_lines.created_at >= ?", 12.months.ago) if @time_range == "last_12_months"
    if @project_ids.any?
      salons = Campfire.joins(:recording)
                       .where(recordings: { bucket_type: "Project", bucket_id: @project_ids })
                       .select(:id)
      lignes = lignes.where(campfire_id: salons)
    end

    lignes.includes(:creator, campfire: { recording: :bucket })
          .order(created_at: :desc).limit(CONVERSATION_LIMIT)
          .filter_map do |ligne|
      salon = ligne.campfire.recording
      next unless salon # un salon sans recording n'a pas d'écran où mener

      { kind: "chat", texte: ligne.body.to_s, auteur: ligne.creator, at: ligne.created_at,
        lieu: "#{salon.title} · #{salon.bucket.name}",
        url: Messagerie::Liens.salon(salon, message: ligne.id) }
    end
  end

  def ping_message_results
    messages = PingMessage.visible_to(Current.user, current_hub).search(@q)
    messages = messages.where(creator_id: @person_id) if @person_id
    messages = messages.where("ping_messages.created_at >= ?", 12.months.ago) if @time_range == "last_12_months"

    messages.includes(:creator, ping_conversation: :participants)
            .order(created_at: :desc).limit(CONVERSATION_LIMIT)
            .map do |message|
      conversation = message.ping_conversation
      autres = conversation.participants.reject { |u| u.id == Current.user&.id }
      { kind: "ping", texte: message.body.to_s, auteur: message.creator, at: message.created_at,
        lieu: autres.map(&:display_name).join(", ").presence || t("ui.search_ping_seul"),
        url: Messagerie::Liens.direct(conversation, message: message.id) }
    end
  end

  # Jump-to payload (ISC-174): projects, people, recent items, suggestions.
  def build_jump
    like = "%#{Recording.sanitize_sql_like(@q)}%"
    {
      projects: visible_projects.select { |p| p.name.match?(/#{Regexp.escape(@q)}/i) }.first(6),
      people: current_hub.users.nom_ou_email_like(like).limit(6), # #1063 — le nom se compose désormais
      recents: jump_recents_for(@q),
      suggestions: suggestions_for(@q)
    }
  end

  # #822 — LE JUMP OUVERT SANS SAISIE N'EST PLUS VIDE.
  #
  # Il l'était : `empty_jump` rendait quatre listes vides, et il fallait taper
  # pour voir quoi que ce soit. Chez eux, ⌘J propose dès l'ouverture ce qu'on a
  # RÉCEMMENT OUVERT — c'est ce qui en fait un raccourci plutôt qu'un champ de
  # recherche de plus.
  #
  # Mes projets d'abord (étoilés puis récemment visités), puis mes derniers
  # éléments consultés. Les deux viennent de MES traces, pas de la fraîcheur du
  # hub : c'est toute la différence entre « ce que j'ai ouvert » et « ce qui a
  # bougé chez les autres ».
  # #822 — MES RÉCENTS EN TÊTE quand ils correspondent à la saisie.
  #
  # Le comportement d'avant est GARDÉ, pas remplacé : la recherche rend toujours
  # ce qu'elle rendait, dans son ordre. On fait seulement remonter ceux que j'ai
  # déjà ouverts — entre deux titres qui matchent, celui que je connais est
  # presque toujours celui que je cherche.
  #
  # Aucun doublon : un élément récent qui matche sort de la liste générale.
  def jump_recents_for(query)
    trouves = Recording.visible_to(Current.user, current_hub).active.search(query)
                       .order(updated_at: :desc).includes(:bucket).limit(20).to_a
    return trouves.first(6) if trouves.empty?

    vus = RecordingVisit.where(user: Current.user, recording_id: trouves.map(&:id))
                        .order(visited_at: :desc).pluck(:recording_id)
    rang = vus.each_with_index.to_h

    connus, autres = trouves.partition { |r| rang.key?(r.id) }
    (connus.sort_by { |r| rang[r.id] } + autres).first(6)
  end

  def empty_jump
    { projects: recent_projects.first(6), people: [],
      recents: recent_recordings.first(6), suggestions: [] }
  end

  # Mes projets, les étoilés en tête — l'ordre de l'accueil (article 1159).
  def recent_projects
    etoiles = ProjectMembership.where(user: Current.user, starred: true).pluck(:project_id).to_set
    visites = ProjectVisit.where(user: Current.user).order(visited_at: :desc).pluck(:project_id)
    rang = visites.each_with_index.to_h

    visible_projects.sort_by { |p| [ etoiles.include?(p.id) ? 0 : 1, rang[p.id] || Float::INFINITY, p.name.to_s ] }
  end

  # Mes derniers éléments consultés, dans l'ordre inverse de la consultation.
  #
  # La VISIBILITÉ est re-vérifiée à la lecture, jamais présumée de la trace : un
  # élément corbeillé, archivé, ou d'un projet dont on m'a retiré reste dans mon
  # journal mais ne doit PLUS apparaître. Une trace n'est pas un droit d'accès.
  def recent_recordings
    ids = RecordingVisit.where(user: Current.user).order(visited_at: :desc).limit(30).pluck(:recording_id)
    return [] if ids.empty?

    visibles = Recording.visible_to(Current.user, current_hub).active
                        .where(id: ids).includes(:bucket).index_by(&:id)
    ids.filter_map { |id| visibles[id] }
  end


  # Suggestions to the right of Jump-to: distinct recent titles containing the
  # query (ISC-174/181 — keyword suggestions, no boolean operators invented).
  def suggestions_for(query)
    Recording.visible_to(Current.user, current_hub).active.search(query)
             .order(updated_at: :desc).limit(5).map(&:title).compact.uniq.first(5)
  end
end
