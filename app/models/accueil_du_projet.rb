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
class AccueilDuProjet
  APERCU = 3
  EXCERPT_MAX = 110

  attr_reader :user, :projet, :hub

  # Le projet `id`, s'il est ouvrable par `user` dans son hub (l'un des siens) ;
  # sinon nil.
  def self.trouver(user, id)
    projet = Project.where(hub_id: user.memberships.select(:hub_id)).find_by(id: id)
    return nil unless projet

    # Le projet du Terranova Builder n'a pas de page de projet (la v1 renvoie
    # vers la lentille) : rien à montrer ici.
    return nil if projet.builder?

    Project.openable_by(user, projet.hub).where(is_template: false).find_by(id: projet.id)
  end

  def initialize(user, projet)
    @user = user
    @projet = projet
    @hub = projet.hub
  end

  def read_only
    @read_only = projet.read_only_for?(user) unless defined?(@read_only)
    @read_only
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        kind: I18n.t("enums.project_kind.#{projet.kind}", default: projet.kind),
        pole: pole(projet.pole),
        description: projet.description.to_plain_text.to_s.strip.presence,
        archived: projet.status == "archived",
        read_only: read_only,
        access: projet.access,
        demande_acces: read_only ? demande_acces : nil,
        # « Réglages du projet » s'ouvre aux admins du projet et du hub.
        gerer: projet.manageable_by?(user),
        # La barre permanente de la v1 (`projects/show` : étoile du titre, ··· des réglages).
        etoile: etoile?, membre: membre?, moi: user.id,
        # « Quitter ce projet » : membre, et pas le dernier humain (le serveur refuse sinon).
        peut_quitter: membre? && !projet.last_human_member?(user),
        # « Enregistrer comme modèle » : réglage du projet, jamais sur un modèle ni sur le QG.
        peut_modele: projet.manageable_by?(user) && !(projet.is_template? || projet.hq?),
        hq: projet.hq?,
        # Le ··· de la v1 (`projects/_settings_menu`) : « Partagé au réseau Nova » (le geste est réservé aux admins du hub,
        # le serveur le refuse aux autres) et, pour un projet design, les liens vers ce que le Designer a pris.
        nova_partage: projet.shared_to_nova_network?,
        design: projet.design?,
        conception_url: (projet.design? ? routes.project_conception_path(projet) : nil),
        outils_anciens: outils_anciens
      },
      chat: chat,
      outils: outils.filter_map { |t| outil(t) },
      mis_en_avant: mis_en_avant,
      membres: membres
    }
  end

  private

  def routes = Rails.application.routes.url_helpers

  # Projet design : « Conception (ancienne) » et les outils que le Designer a pris (tâches, documents), encore
  # lisibles d'ici (`_settings_menu`). Leurs pages v1 ne repassent pas par `projects#show` : pas de boucle.
  def outils_anciens
    return [] unless projet.design?

    projet.design_moved_tools.includes(:root_recording).filter_map do |tool|
      racine = tool.root_recording
      next unless racine

      { nom: I18n.t("ui.outil_ancien", nom: tool.display_name),
        url: tool.kind == "todoset" ? routes.todoset_path(racine) : routes.vault_path(racine) }
    end
  end

  def membre? = projet.members.include?(user)

  def etoile?
    ProjectMembership.where(user: user, project: projet, starred: true).exists?
  end

  # Le bouton « Chat » de la barre du projet (`projects/_chat_button` en v1) : offert par le hub, ses
  # salons (ouverts dans la Messagerie : `id` est celui du RECORDING) avec leur non-lu, et ce que je
  # peux en faire : l'allumer ou l'éteindre est un réglage du projet (`manageable_by?`), jamais en
  # lecture seule.
  def chat
    offert = Tool.hub_offers?("campfire", hub)
    return { offert: false, actif: false, peut_gerer: false, salons: [] } unless offert

    salons = projet.salons
    allumes = salons.select(&:enabled)
    non_lus = Campfire.unread_counts_by_tool_for(user, allumes)
    {
      offert: true,
      actif: allumes.any?,
      peut_gerer: !read_only && projet.manageable_by?(user),
      salons: allumes.map { |t| { id: t.root_recording.id, nom: t.display_name, non_lus: non_lus[t.id].to_i } }
    }
  end

  def outils = projet.tab_tools(hub).includes(:root_recording).to_a

  # Le `mailto:` pré-rédigé du bandeau v1, à l'admin du hub membre du projet,
  # à défaut un membre, à défaut le créateur ; nil sans adresse.
  def demande_acces
    aides = ApplicationController.helpers
    destinataire = aides.project_access_contact(projet)
    return nil if destinataire&.email_address.blank?

    aides.project_access_request_mailto(projet, destinataire)
  end

  # Un outil sans racine active ni adresse n'a rien à ouvrir (l'onglet v1
  # disparaît aussi, `ProjectsHelper#tool_destination`).
  def outil(tool)
    racine = tool.root_recording if tool.root_recording&.status == "active"
    url = ApplicationController.helpers.safe_external_url(tool.url) if Tool::URL_KINDS.include?(tool.kind)
    return nil unless racine || url || tool.kind == "reporting"

    {
      id: tool.id, kind: tool.kind, name: tool.display_name,
      description: tool.description.presence,
      racine: racine&.id, url: url,
      # Où mène la carte d'un outil Participants : la page de la session (Academy) ou l'écran de l'outil, quand l'écran
      # React existe (outil affiché, ni gabarit ni Builder) ; null sinon (la carte garde la porte v1).
      chemin: (racine && tool.kind == "participant_list" ? LienV2.app_path(racine) : nil),
      apercu: racine ? apercu(tool.kind, racine) : []
    }.merge(racine && tool.kind == "todoset" ? { for_me: for_me(racine) } : {})
  end

  def apercu(kind, racine)
    case kind
    when "message_board" then derniers_messages(racine)
    when "todoset" then listes_ouvertes(racine)
    when "vault" then derniers_du_coffre(racine)
    when "card_table" then colonnes(racine)
    else []
    end
  end

  # Les derniers messages du tableau, du plus récent au plus ancien.
  def derniers_messages(tableau)
    rows = tableau.children.where(recordable_type: "Message").active
                  .includes(:creator, recordable: :rich_text_body)
                  .order(created_at: :desc, id: :desc).limit(APERCU).to_a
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
  def listes_ouvertes(todoset)
    listes, vers_liste = todo_tree(todoset)
    return [] if listes.empty?

    totaux = Hash.new(0)
    faites = Hash.new(0)
    Recording.active.where(recordable_type: "Todo", parent_id: vers_liste.keys)
             .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
             .pluck(:parent_id, "todos.completed").each do |parent, fait|
      totaux[vers_liste[parent]] += 1
      faites[vers_liste[parent]] += 1 if fait
    end

    listes.reject { |l| totaux[l.id].positive? && faites[l.id] == totaux[l.id] }.first(APERCU).map do |l|
      { id: l.id, title: l.title, faites: faites[l.id], total: totaux[l.id] }
    end
  end

  # The active lists of a todoset (v1 order, the loose list aside) and, for
  # every active list or group, the list it counts towards.
  def todo_tree(todoset)
    @todo_trees ||= {}
    @todo_trees[todoset.id] ||= begin
      listes = todoset.children.where(recordable_type: "Todolist").without_loose_todolist
                      .active.order(:position, :created_at).to_a
      vers_liste = listes.to_h { |l| [ l.id, l.id ] }
      if listes.any?
        Recording.where(recordable_type: "TodoGroup", parent_id: listes.map(&:id)).active.pluck(:id, :parent_id)
                 .each { |groupe, liste| vers_liste[groupe] = liste }
      end
      [ listes, vers_liste ]
    end
  end

  # « Pour toi » : my incomplete to-dos assigned to me in this todoset (its
  # lists, their groups and its loose to-dos), soonest due first, undated last.
  def for_me(todoset)
    _listes, vers_liste = todo_tree(todoset)
    parents = vers_liste.keys
    loose = todoset.loose_todolist
    parents << loose.id if loose
    return [] if parents.empty?

    Recording.active.where(recordable_type: "Todo", parent_id: parents)
             .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
             .where(todos: { completed: false })
             .where("EXISTS (SELECT 1 FROM todo_assignments ta WHERE ta.todo_id = todos.id AND ta.user_id = ?)", user.id)
             .order(Arel.sql("todos.due_on ASC NULLS LAST, recordings.position ASC NULLS LAST, recordings.id ASC"))
             .limit(APERCU)
             .pluck(:id, :title, "todos.due_on")
             .map { |id, title, due_on| { id: id, title: title, due_on: due_on&.iso8601 } }
  end

  # Les derniers éléments déposés à la racine du coffre.
  def derniers_du_coffre(coffre)
    rows = coffre.children.where(recordable_type: %w[Document Upload CloudLink Vault]).active
                 .includes(:creator)
                 .order(updated_at: :desc, id: :desc).limit(APERCU).to_a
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
    actors = Event.where(bucket_id: projet.id, target_type: "Recording", target_id: ids, action: %w[created updated])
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
  def colonnes(tableau)
    cols = tableau.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).limit(APERCU).to_a
    cartes = Recording.where(recordable_type: "Card", parent_id: cols.map(&:id)).active.group(:parent_id).count
    cols.map { |c| { id: c.id, title: c.title, total: cartes[c.id].to_i } }
  end

  def mis_en_avant
    Recording.visible_to(user, hub).where(bucket_id: projet.id).active.spotlighted.map do |r|
      type = r.recordable_type
      { id: r.id, title: r.title.presence, type: I18n.t("search.types.#{type.underscore}", default: type.titleize) }
    end
  end

  # Les personnes du projet, par nom, comme la barre v1 ; Nova (membre de
  # chaque projet) n'est pas une personne.
  def membres
    projet.members.par_nom.select(&:human?).map { |u| { id: u.id, name: u.display_name } }
  end

  # Le pôle, comme la liste des projets (`ProjetsPersonnels`).
  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: ApplicationController.helpers.pole_color_of(pole) }
  end
end
