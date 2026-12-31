# v2 : la recherche, tous mes hubs fusionnés (comme « Mes tâches », l'Agenda et
# les Projets).
#
# Aucune règle d'accès n'est réécrite ici. Hub par hub, on reprend celle de
# l'écran v1 (`SearchController#build_results`) :
#   · `Recording.visible_to(user, hub)` : le projet est dans le hub ET (ouvert à
#     tous, OU j'en suis membre, OU je suis admin du hub). Ni `openable_by` ni
#     la vitrine Academy : une session dont je ne suis pas ne remonte pas dans
#     une recherche (ISC-1073/1074) ;
#   · `Recording.search` : titre ou corps riche, insensible aux accents ;
#   · `active` : ni corbeille ni archivé.
# Les facettes de la v1 suivent : outil (chats compris), tri, période, personne, projets
# (dont le projet courant, `scope=current`), « masquer les chats et les messages directs »,
# « inclure les archivés ». S'y ajoutent les trois autres sections de la page v1 :
# les projets (nom), les conversations (lignes de chat et messages directs) et les
# contacts du hub, chacune avec la règle d'accès de la v1.
#
# Contrairement à la v1 (le hub de la session), l'écran réunit tous mes hubs ; `hub_id`
# le ramène à UN de mes hubs (jamais un hub dont je ne suis pas membre).
class PersonalSearch
  TOOLS = SearchController::TOOL_FACETS
  SORTS = SearchController::SORTS
  PERIODS = SearchController::TIME_RANGES
  LIMIT = 100 # comme la v1, mais pour tous les hubs réunis
  EXCERPT = 160
  Q_MAX = 200 # au-delà, ce n'est plus une recherche
  MAX_PROJECTS = 20 # puces de projets retenues
  CONTACTS_LIMIT = 20 # comme la v1, par hub
  CONVERSATIONS_LIMIT = SearchController::CONVERSATION_LIMIT # 50, comme la v1

  attr_reader :user, :q, :tool, :sort_order, :period, :without_chats, :archives

  # `person` : un id d'auteur ; `projects` : des ids de projets ; `scope`/`project` : le
  # `scope=current&project_id=` de la v1 (Maj+Entrée), qui REMPLACE `projects` ; `hub_id` : un
  # seul de mes hubs. Tout ce qui est inconnu ou hors de mes hubs tombe sans bruit.
  def initialize(user, q:, tool: nil, sort_order: nil, period: nil, person: nil, without_chats: false,
                 archives: false, projects: nil, scope: nil, project: nil, hub_id: nil, contacts: true)
    @user = user
    @allowed_contacts = contacts
    @q = q.to_s.strip.first(Q_MAX)
    @tool = TOOLS.key?(tool.to_s) ? tool.to_s : nil
    @sort_order = SORTS.include?(sort_order.to_s) ? sort_order.to_s : "best_match"
    @period = PERIODS.include?(period.to_s) ? period.to_s : "last_12_months"
    @without_chats = ActiveModel::Type::Boolean.new.cast(without_chats) == true
    @archives = ActiveModel::Type::Boolean.new.cast(archives) == true
    @requested_person = integer(person)
    @requested_hub = integer(hub_id)
    ids = scope.to_s == "current" && integer(project) ? [ integer(project) ] : Array(projects).flat_map { _1.to_s.split(",") }.filter_map { integer(_1) }
    @requested_projects = ids.uniq.first(MAX_PROJECTS)
  end

  # Tous mes hubs (le sélecteur), dans l'ordre d'arrivée.
  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  # Les hubs où l'on cherche : celui qu'on a demandé s'il est des miens, sinon tous.
  def searched_hubs
    @searched_hubs ||= hubs.select { _1.id == @requested_hub }.presence || hubs
  end

  # Le hub retenu quand on cherche dans UN seul (celui qu'on a demandé, s'il est des miens).
  def hub_id = hubs.any? { _1.id == @requested_hub } ? @requested_hub : nil

  # Les personnes que je peux choisir : celles de mes hubs cherchés (la v1 : celles du hub).
  def people
    @people ||= User.joins(:memberships).where(memberships: { hub_id: searched_hubs.map(&:id) }).distinct.by_name
                       .map { { id: _1.id, name: _1.display_name } }
  end

  # Un auteur hors de mes hubs cherchés est ignoré (et l'écran le dit) : la v1 le laissait
  # filtrer sur un id quelconque, sans résultat.
  def person_id
    return nil unless @requested_person

    @person_id ||= people.any? { _1[:id] == @requested_person } ? @requested_person : nil
  end

  def ignored_person? = @requested_person.present? && person_id.nil?

  # Les projets que la recherche peut restreindre, tels que la v1 les accepte : tout projet
  # lisible (`accessible_to`, archivé compris : on arrive de la page d'un projet archivé),
  # jamais celui d'un autre hub ou fermé.
  def retained_projects
    @retained_projects ||= if @requested_projects.empty?
      []
    else
      searched_hubs.flat_map { |hub| Project.accessible_to(user, hub).where(id: @requested_projects).to_a }
                   .sort_by { [ _1.name.to_s.downcase, _1.id ] }
    end
  end

  def project_ids = retained_projects.map(&:id)

  def as_json(*)
    {
      q: q, tool: tool, sort_order: sort_order, period: period,
      person: person_id, ignored_person: ignored_person?,
      without_chats: without_chats, archives: archives, hub_id: hub_id,
      projects: retained_projects.map { { id: _1.id, name: _1.name } },
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      tools: TOOLS.keys.map { |k| { key: k, label: I18n.t("ui.search_facet_#{k}") } },
      results: results,
      truncated: truncated?,
      found_projects: found_projects,
      conversations: conversations,
      contacts: contacts,
      facets: facets
    }
  end

  def results
    return [] if q.blank?

    @results ||= begin
      # Un même recording ne doit sortir qu'une fois. On le
      # garde une fois, sous le hub de son projet s'il est à moi, sinon sous le
      # premier des miens qui le montre (comme la porte /ouvrir).
      seen = {}
      searched_hubs.each do |hub|
        of_the_hub(hub).each do |r|
          seen[r.id] = [ r, hub ] if !seen.key?(r.id) || r.bucket.hub_id == hub.id
        end
      end
      rows = sorted(seen.values)
      @truncated = rows.size > LIMIT
      rows = rows.first(LIMIT)
      preload(rows.map(&:first))
      rows.map { |r, hub| row(r, hub) }
    end
  end

  # Les projets dont le NOM contient le terme (la section « Projets » de la v1) : la règle
  # de la liste des projets (`consultables_in_search`), hub par hub. Les filtres de
  # la page ne les touchent pas, comme en v1.
  def found_projects
    return [] if q.blank?

    reason = /#{Regexp.escape(q)}/i
    @found_projects ||= searched_hubs.flat_map do |hub|
      projects_of(hub).select { _1.name.to_s.match?(reason) }.map { { id: _1.id, name: _1.name, hub_id: hub.id } }
    end
  end

  # Les lignes de chat et les messages directs (#801), hors spine : leur propre section. Les
  # deux sont bornés par ma visibilité (mes salons, mes conversations) avant tout ILIKE.
  def conversations
    return [] if q.blank? || without_chats
    # La facette d'outil est une restriction : sous « Messages » ou « Tâches » elles n'ont
    # rien à faire ; sous « Chats » elles sont le sujet.
    return [] if tool.present? && tool != "chats"

    @conversations ||= searched_hubs.flat_map { |hub| chat_rows(hub) + (project_ids.any? ? [] : messages_directs(hub)) }
                                    .sort_by { -_1[:at].to_i }.first(CONVERSATIONS_LIMIT)
                                    .map { |h| h.except(:at) }
  end

  # La section « Contacts » : ceux du hub dont le nom, l'organisation ou l'e-mail contient le
  # terme, comme la v1 (20 au plus par hub, nom et e-mail, sans lien).
  def contacts
    return [] if q.blank? || !@allowed_contacts

    @contacts ||= begin
      like = "%#{Contact.sanitize_sql_like(q)}%"
      searched_hubs.flat_map do |hub|
        Contact.where(hub: hub)
               .where("first_name ILIKE :l OR last_name ILIKE :l OR organisation_name ILIKE :l OR email ILIKE :l", l: like)
               .limit(CONTACTS_LIMIT)
               .map { { id: _1.id, name: _1.display_name, email: _1.email, hub_id: hub.id } }
      end
    end
  end

  # Les listes des filtres : personnes de mes hubs cherchés, projets que je peux restreindre.
  # Rien de plus que ce que la v1 propose dans ses menus.
  def facets
    return { people: [], projects: [] } if q.blank?

    { people: people,
      projects: searched_hubs.flat_map { |hub| projects_of(hub).map { { id: _1.id, name: _1.name, hub_id: hub.id } } } }
  end

  # Plus de LIMITE résultats : l'écran le dit (« précise ta recherche »).
  def truncated?
    results
    @truncated || false
  end

  private

  def integer(value)
    v = value.to_s
    v.match?(/\A\d{1,12}\z/) && v.to_i.positive? ? v.to_i : nil
  end

  def projects_of(hub)
    (@projects_of ||= {})[hub.id] ||= Project.consultables_in_search(user, hub).to_a
  end

  def chat_rows(hub)
    rows = CampfireLine.visible_to(user, hub).search(q)
    # Auteur, période et projets sont poussés DANS la requête : filtrer après le plafond
    # perdrait des résultats en silence.
    rows = rows.where(creator_id: person_id) if person_id
    rows = rows.where("campfire_lines.created_at >= ?", 12.months.ago) if period == "last_12_months"
    if project_ids.any?
      channels = Campfire.joins(:recording)
                       .where(recordings: { bucket_type: "Project", bucket_id: project_ids })
                       .select(:id)
      rows = rows.where(campfire_id: channels)
    end

    rows.includes(:creator, campfire: { recording: :bucket })
          .order(created_at: :desc).limit(CONVERSATIONS_LIMIT)
          .filter_map do |row|
      channel = row.campfire.recording
      next unless channel # un salon sans recording n'a pas d'écran où mener

      conversation(:chat, row.body, row.creator, row.created_at, hub,
                   location: "#{channel.title} · #{channel.bucket.name}",
                   url: MessagingHub::Links.room(channel, message: row.id, hub: hub.id))
    end
  end

  def messages_directs(hub)
    messages = PingMessage.visible_to(user, hub).search(q)
    messages = messages.where(creator_id: person_id) if person_id
    messages = messages.where("ping_messages.created_at >= ?", 12.months.ago) if period == "last_12_months"

    messages.includes(:creator, ping_conversation: :participants)
            .order(created_at: :desc).limit(CONVERSATIONS_LIMIT)
            .map do |message|
      other = message.ping_conversation.participants.reject { _1.id == user.id }
      conversation(:ping, message.body, message.creator, message.created_at, hub,
                   location: other.map(&:display_name).join(", ").presence || I18n.t("ui.search_ping_seul"),
                   url: MessagingHub::Links.direct(message.ping_conversation, message: message.id, hub: hub.id))
    end
  end

  def conversation(kind, text, author, date, hub, location:, url:)
    { kind: kind.to_s, label: I18n.t("ui.search_kind_#{kind}"), excerpt: segments(text.to_s), author: author&.display_name,
      date: date.iso8601, at: date, location: location, url: url, hub_id: hub.id }
  end

  # Un texte nu, en segments : l'écran surligne les `found` sans jamais injecter de HTML.
  def segments(text)
    pane = helpers.search_plain_excerpt(text, q, length: EXCERPT)
    pane.split(/(#{Regexp.escape(q)})/i).reject(&:empty?).map { |chunk| { text: chunk, found: chunk.casecmp?(q) } }
  end

  # La requête de l'écran v1 (`SearchController#build_results`), ordre compris,
  # AVANT la limite. Une ligne de plus que la limite dit qu'on a tronqué.
  def of_the_hub(hub)
    scope = Recording.visible_to(user, hub).search(q)
                     .preload(:creator, :recordable, bucket: :hub, parent: [ :parent, :recordable ])
    scope = archives ? scope.where(status: %w[active archived]) : scope.active
    scope = scope.where(bucket_id: project_ids) if project_ids.any?
    scope = scope.where(recordable_type: TOOLS[tool]) if tool
    scope = scope.where(creator_id: person_id) if person_id
    scope = scope.without_chats if without_chats
    scope = scope.where("recordings.updated_at >= ?", 12.months.ago) if period == "last_12_months"
    scope.search_order(q, sort_order).limit(LIMIT + 1).to_a
  end

  # La fusion des hubs garde l'ordre de la v1 : le rang `match_rank` (titre
  # avant corps) calculé par la base, puis la fraîcheur.
  def sorted(rows)
    rows.sort_by do |r, _|
      rank = sort_order == "best_match" ? r.match_rank.to_i : 0
      [ rank, -r.updated_at.to_f, -r.id ]
    end
  end

  # En requêtes groupées, jamais une par ligne : le corps riche (l'extrait) et
  # les assignés des tâches (ISC-176).
  def preload(recordings)
    with_body = recordings.map(&:recordable).select { _1.class.reflect_on_association(:rich_text_body) }
    ActiveRecord::Associations::Preloader.new(records: with_body, associations: :rich_text_body).call if with_body.any?
    tasks = recordings.select { _1.recordable_type == "Todo" }.map(&:recordable)
    ActiveRecord::Associations::Preloader.new(records: tasks, associations: :assignees).call if tasks.any?
  end

  def row(recording, hub)
    {
      id: recording.id,
      hub_id: hub.id,
      type: recording.recordable_type,
      type_label: helpers.recordable_label(recording.recordable_type),
      title: recording.title.to_s,
      canceled: recording.recordable_type == "ScheduleEntry" && recording.recordable.cancelled?,
      contenant: helpers.search_holder_label(recording),
      excerpt: excerpt(recording),
      project: { id: recording.bucket.id, name: recording.bucket.name },
      author: recording.creator&.display_name,
      date: recording.updated_at.iso8601,
      event: event(recording),
      task: task(recording)
    }
  end

  # L'heure d'un événement, comme la v1 : début, ou journée entière.
  def event(recording)
    return nil unless recording.recordable_type == "ScheduleEntry"

    e = recording.recordable
    { start: e.starts_at&.iso8601, all_day: e.all_day? }
  end

  # L'état d'une tâche, comme la v1 : faite ou non, et ses assignés.
  def task(recording)
    return nil unless recording.recordable_type == "Todo"

    t = recording.recordable
    { done: t.completed?, assigned: t.assignees.map(&:display_name) }
  end

  # L'extrait de la v1 (`search_excerpt`), en segments : l'app web surligne les
  # segments `found` sans jamais injecter de HTML. Nil quand il n'y a pas de
  # corps : la v1 retombait alors sur le titre, déjà affiché juste au-dessus.
  def excerpt(recording)
    body = recording.recordable.respond_to?(:body) ? recording.recordable.body : nil
    text = body&.to_plain_text.to_s.squish
    return nil if text.blank?

    segments(text)
  end

  def helpers = ApplicationController.helpers
end
