# v2 : la page d'accueil d'un projet (`ProjectsController#show` en v1), pour
# l'app React : son en-tête, ses outils avec un aperçu, « Mis en avant » et les
# personnes du projet.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout dans SON hub, qui doit être l'un des miens, parmi
#     `Project.openable_by` de ce hub (la porte de l'écran v1) ; ni gabarit,
#     ni session Academy fermée (`trouver`) ;
#   · « lecture seule » = `Project#read_only_for?`, la garde que lit l'écran
#     v1 (son bandeau ambre). Un projet archivé reste écrivable comme en v1 :
#     `archived` n'est qu'une pastille ;
#   · les outils sont les onglets de la v1 (`Project#tab_tools`, l'ordre et le
#     nom réglés dans « Réglages du projet »), et eux seuls : ni le calendrier
#     ni les salons de chat, que la v1 sort aussi des onglets (2026-12-02) ;
#     l'adresse d'un lien externe passe par `safe_external_url` (http/https) ;
#   · le bandeau de lecture seule propose « Demander l'accès » comme la v1
#     (`ProjectsHelper#project_access_contact`), et seulement s'il y a
#     quelqu'un à qui écrire ;
#   · « Mis en avant » reprend `SpotlightsHelper#spotlighted_recordings`
#     (`Recording.visible_to`), sans rien y ajouter.
# Les aperçus sont lus dans les racines actives des outils, comme les écrans
# v1 de ces outils : les derniers messages, les listes de tâches pas encore
# terminées, les derniers éléments du coffre, les colonnes d'un tableau.
#
# The cards of the v2 mockup read a little more, always from the same roots and
# the same active-only children (nothing a tool's own screen would not show):
#   · a message carries its author, a plain-text excerpt, its comment count and
#     `read` (a `Read` row of mine, the rule of the Messages tab; my own message
#     is never new to me);
#   · a todoset carries `for_me`: my incomplete to-dos assigned to me in ITS
#     lists (groups and loose to-dos included), soonest due first;
#   · a vault item carries `updated_at`, `edited_by` (the actor of its latest
#     created/updated event, else its creator), `file_kind` for an upload and
#     `items_count` for a folder.
# Every extra is batched over the three rows: no query per row.
class ProjectHome
  PREVIEW = 3
  EXCERPT_MAX = 110

  attr_reader :user, :project, :hub

  # Le projet `id`, s'il est ouvrable par `user` dans son hub (l'un des siens) ;
  # sinon nil.
  def self.find(user, id)
    project = Project.where(hub_id: user.memberships.select(:hub_id)).find_by(id: id)
    return nil unless project

    Project.openable_by(user, project.hub).where(is_template: false).find_by(id: project.id)
  end

  def initialize(user, project)
    @user = user
    @project = project
    @hub = project.hub
  end

  def read_only
    @read_only = project.read_only_for?(user) unless defined?(@read_only)
    @read_only
  end

  def as_json(*)
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        kind: I18n.t("enums.project_kind.#{project.kind}", default: project.kind),
        pole: pole(project.pole),
        description: project.description.to_plain_text.to_s.strip.presence,
        archived: project.status == "archived",
        read_only: read_only,
        access: project.access,
        access_request: read_only ? access_request : nil,
        # « Réglages du projet » s'ouvre aux admins du projet et du hub.
        manage: project.manageable_by?(user),
        # La barre permanente de la v1 (`projects/show` : étoile du titre, ··· des réglages).
        star: star?, member: member?, me: user.id,
        # « Quitter ce projet » : membre, et pas le dernier humain (le serveur refuse sinon).
        can_leave: member? && !project.last_human_member?(user),
        # « Enregistrer comme modèle » : réglage du projet, jamais sur un modèle ni sur le QG.
        can_make_template: project.manageable_by?(user) && !(project.is_template? || project.hq?),
        hq: project.hq?,
        # Le ··· de la v1 (`projects/_settings_menu`) : « Partagé au réseau Nova » (le geste est réservé aux admins du hub,
        # le serveur le refuse aux autres) et, pour un projet design, les liens vers ce que le Designer a pris.
        nova_sharing: project.shared_to_nova_network?,
        design: project.design?,
        conception_url: (project.design? ? routes.project_conception_path(project) : nil),
        former_tools: former_tools
      },
      chat: chat,
      tools: tools.filter_map { |t| tool(t) },
      featured: featured,
      members: members
    }
  end

  private

  def routes = Rails.application.routes.url_helpers

  # Projet design : « Conception (ancienne) » et les outils que le Designer a pris (tâches, documents), encore
  # lisibles d'ici (`_settings_menu`). Leurs pages v1 ne repassent pas par `projects#show` : pas de boucle.
  def former_tools
    return [] unless project.design?

    project.design_moved_tools.includes(:root_recording).filter_map do |tool|
      root = tool.root_recording
      next unless root

      { name: I18n.t("ui.outil_ancien", name: tool.display_name),
        url: tool.kind == "todoset" ? routes.todoset_path(root) : routes.vault_path(root) }
    end
  end

  def member? = project.members.include?(user)

  def star?
    ProjectMembership.where(user: user, project: project, starred: true).exists?
  end

  # Le bouton « Chat » de la barre du projet (`projects/_chat_button` en v1) : offert par le hub, ses
  # salons (ouverts dans la Messagerie : `id` est celui du RECORDING) avec leur non-lu, et ce que je
  # peux en faire : l'allumer ou l'éteindre est un réglage du projet (`manageable_by?`), jamais en
  # lecture seule.
  def chat
    offered = Tool.hub_offers?("campfire", hub)
    return { offered: false, active: false, can_manage: false, rooms: [] } unless offered

    channels = project.rooms
    on = channels.select(&:enabled)
    unread = Campfire.unread_counts_by_tool_for(user, on)
    {
      offered: true,
      active: on.any?,
      can_manage: !read_only && project.manageable_by?(user),
      rooms: on.map { |t| { id: t.root_recording.id, name: t.display_name, unread: unread[t.id].to_i } }
    }
  end

  def tools = project.tab_tools(hub).includes(:root_recording).to_a

  # Le `mailto:` pré-rédigé du bandeau v1, à l'admin du hub membre du projet,
  # à défaut un membre, à défaut le créateur ; nil sans adresse.
  def access_request
    helps = ApplicationController.helpers
    recipient = helps.project_access_contact(project)
    return nil if recipient&.email_address.blank?

    helps.project_access_request_mailto(project, recipient)
  end

  # Un outil sans racine active ni adresse n'a rien à ouvrir (l'onglet v1
  # disparaît aussi, `ProjectsHelper#tool_destination`).
  def tool(tool)
    root = tool.root_recording if tool.root_recording&.status == "active"
    url = ApplicationController.helpers.safe_external_url(tool.url) if Tool::URL_KINDS.include?(tool.kind)
    return nil unless root || url || tool.kind == "reporting"

    {
      id: tool.id, kind: tool.kind, name: tool.display_name,
      description: tool.description.presence,
      root: root&.id, url: url,
      # Où mène la carte d'un outil Participants : la page de la session (Academy) ou l'écran de l'outil, quand l'écran
      # React existe (outil affiché, ni gabarit ni Builder) ; null sinon (la carte garde la porte v1).
      path: (root && tool.kind == "participant_list" ? LinkV2.app_path(root) : nil),
      preview: root ? preview(tool.kind, root) : []
    }.merge(root && tool.kind == "todoset" ? { for_me: for_me(root) } : {})
  end

  def preview(kind, root)
    case kind
    when "message_board" then last_messages(root)
    when "todoset" then open_lists(root)
    when "vault" then vault_latest(root)
    when "card_table" then columns(root)
    else []
    end
  end

  # Les derniers messages du tableau, du plus récent au plus ancien.
  def last_messages(table)
    rows = table.children.where(recordable_type: "Message").active
                  .includes(:creator, recordable: :rich_text_body)
                  .order(created_at: :desc, id: :desc).limit(PREVIEW).to_a
    ids = rows.map(&:id)
    comments = Recording.where(parent_id: ids, recordable_type: "Comment").active.group(:parent_id).count
    read = Read.where(user: user, recording_id: ids).pluck(:recording_id).to_set
    rows.map do |r|
      author = r.creator
      {
        id: r.id, title: r.title, detail: author&.display_name,
        author: author && { id: author.id, name: author.display_name },
        excerpt: r.recordable.body.to_plain_text.to_s.squish.truncate(EXCERPT_MAX).presence,
        comments_count: comments[r.id].to_i,
        read: read.include?(r.id) || r.creator_id == user.id,
        created_at: r.created_at.iso8601
      }
    end
  end

  # Les premières listes pas encore terminées, dans l'ordre de la v1, avec
  # « faites sur total » compté comme `TodosetBoard` (tâches des groupes
  # comprises). Une liste vide n'est pas terminée.
  def open_lists(todoset)
    lists, to_list = todo_tree(todoset)
    return [] if lists.empty?

    totals = Hash.new(0)
    done = Hash.new(0)
    Recording.active.where(recordable_type: "Todo", parent_id: to_list.keys)
             .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
             .pluck(:parent_id, "todos.completed").each do |parent, the_done|
      totals[to_list[parent]] += 1
      done[to_list[parent]] += 1 if the_done
    end

    lists.reject { |l| totals[l.id].positive? && done[l.id] == totals[l.id] }.first(PREVIEW).map do |l|
      { id: l.id, title: l.title, done: done[l.id], total: totals[l.id] }
    end
  end

  # The active lists of a todoset (v1 order, the loose list aside) and, for
  # every active list or group, the list it counts towards.
  def todo_tree(todoset)
    @todo_trees ||= {}
    @todo_trees[todoset.id] ||= begin
      lists = todoset.children.where(recordable_type: "Todolist").without_loose_todolist
                      .active.order(:position, :created_at).to_a
      to_list = lists.to_h { |l| [ l.id, l.id ] }
      if lists.any?
        Recording.where(recordable_type: "TodoGroup", parent_id: lists.map(&:id)).active.pluck(:id, :parent_id)
                 .each { |group, list| to_list[group] = list }
      end
      [ lists, to_list ]
    end
  end

  # « Pour toi » : my incomplete to-dos assigned to me in this todoset (its
  # lists, their groups and its loose to-dos), soonest due first, undated last.
  def for_me(todoset)
    _lists, to_list = todo_tree(todoset)
    parents = to_list.keys
    loose = todoset.loose_todolist
    parents << loose.id if loose
    return [] if parents.empty?

    Recording.active.where(recordable_type: "Todo", parent_id: parents)
             .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
             .where(todos: { completed: false })
             .where("EXISTS (SELECT 1 FROM todo_assignments ta WHERE ta.todo_id = todos.id AND ta.user_id = ?)", user.id)
             .order(Arel.sql("todos.due_on ASC NULLS LAST, recordings.position ASC NULLS LAST, recordings.id ASC"))
             .limit(PREVIEW)
             .pluck(:id, :title, "todos.due_on")
             .map { |id, title, due_on| { id: id, title: title, due_on: due_on&.iso8601 } }
  end

  # Les derniers éléments déposés à la racine du coffre.
  def vault_latest(vault)
    rows = vault.children.where(recordable_type: %w[Document Upload CloudLink Vault]).active
                 .includes(:creator)
                 .order(updated_at: :desc, id: :desc).limit(PREVIEW).to_a
    return [] if rows.empty?

    ids = rows.map(&:id)
    editors = latest_editors(ids)
    folders = rows.select { |r| r.recordable_type == "Vault" }.map(&:id)
    counts = folders.any? ? Recording.where(parent_id: folders, recordable_type: %w[Document Upload CloudLink Vault]).active.group(:parent_id).count : {}
    uploads = rows.select { |r| r.recordable_type == "Upload" }
    content_types = uploads.any? ? upload_content_types(uploads) : {}

    rows.map do |r|
      row = { id: r.id, title: r.title, type: r.recordable_type,
              updated_at: r.updated_at.iso8601, edited_by: editors[r.id] || r.creator&.display_name }
      row[:items_count] = counts[r.id].to_i if r.recordable_type == "Vault"
      row[:file_kind] = file_kind(content_types[r.recordable_id]) if r.recordable_type == "Upload"
      row
    end
  end

  # Who last created or edited each recording, from its events (two queries).
  def latest_editors(ids)
    actors = Event.where(bucket_id: project.id, target_type: "Recording", target_id: ids, action: %w[created updated])
                  .order(Arel.sql("events.target_id, events.created_at DESC, events.id DESC"))
                  .pluck(Arel.sql("DISTINCT ON (events.target_id) events.target_id"), :actor_id).to_h
    names = User.where(id: actors.values.uniq).to_h { |u| [ u.id, u.display_name ] }
    actors.transform_values { |actor_id| names[actor_id] }.compact
  end

  # The content type of each upload's file, by upload id (one query).
  def upload_content_types(uploads)
    ActiveStorage::Attachment.where(record_type: "Upload", record_id: uploads.map(&:recordable_id), name: "file")
                             .joins(:blob).pluck(:record_id, "active_storage_blobs.content_type").to_h
  end

  def file_kind(content_type)
    case content_type.to_s
    when "application/pdf" then "pdf"
    when %r{\Aimage/} then "image"
    else "file"
    end
  end

  # Les premières colonnes du tableau, avec leur nombre de cartes actives.
  def columns(table)
    cols = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).limit(PREVIEW).to_a
    cards = Recording.where(recordable_type: "Card", parent_id: cols.map(&:id)).active.group(:parent_id).count
    cols.map { |c| { id: c.id, title: c.title, total: cards[c.id].to_i } }
  end

  def featured
    Recording.visible_to(user, hub).where(bucket_id: project.id).active.spotlighted.map do |r|
      type = r.recordable_type
      { id: r.id, title: r.title.presence, type: I18n.t("search.types.#{type.underscore}", default: type.titleize) }
    end
  end

  # Les personnes du projet, par nom, comme la barre v1 ; Nova (membre de
  # chaque projet) n'est pas une personne.
  def members
    project.members.by_name.select(&:human?).map { |u| { id: u.id, name: u.display_name } }
  end

  # Le pôle, comme la liste des projets (`PersonalProjects`).
  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: ApplicationController.helpers.pole_color_of(pole) }
  end
end
