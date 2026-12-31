# v2 : la Messagerie telle que l'app React la lit (`Api::V1::MyMessagingController`).
#
# Cet objet ne range rien et ne décide d'aucun accès : la colonne est celle de
# `Messagerie` (mêmes sections, mêmes non-lus, même sourdine), le fil est celui
# du panneau v1 (`dans_le_flux`, les trente dernières lignes ou plus quand le
# trait « Nouveaux messages » est plus haut, puis l'historique par pages). Il
# met seulement en JSON ce que l'écran v1 met en HTML.
class MessagingHub::ForApi
  # 2026-11-16 (Michael : « d'abord vide, quelques secondes, puis tout apparaît
  # d'un coup ») : le fil arrive avec ses dernières lignes, assez pour remplir
  # l'écran, et le reste suit par pages (`older`).
  FIRST_SCREEN = 30
  FORMER_PAGE = 70
  # Ce que lisent les gestes d'un message (réactions, aperçus, corps riche).
  ACTIONS = [ :rich_text_rich_body, { boosts: :booster, mentions: :mentioned_user, link_preview: { image_attachment: :blob } } ].freeze
  # Ce que l'éditeur v2 sait relire quand on modifie un message (le reste est
  # retiré, comme le ferait le rendu ActionText).
  EDITION_TAGS = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4].freeze

  def initialize(user:, hub:)
    @user = user
    @hub = hub
  end

  # La colonne de gauche, dans l'ordre de la v1 : non lus, favoris, QG,
  # dossiers, autres canaux, messages directs.
  def sommaire
    m = MessagingHub.new(user: @user, hub: @hub)
    qg = m.qg
    {
      hub: { id: @hub.id, name: @hub.name },
      non_lus: m.non_lus.map { |l| l.is_a?(MessagingHub::Channel) ? canal(l) : direct(l) },
      # Canaux et messages directs que la personne a mis en favori (2026-12-23).
      favoris: m.favoris.map { |l| l.is_a?(MessagingHub::Channel) ? canal(l) : direct(l) },
      qg: qg && { titre: qg.titre, canaux: qg.canaux.map { |c| canal(c, court: true) } },
      sections: m.sections.map do |s|
        { cle: s.cle, titre: s.titre, couleur: (s.dossier && folder_color(s.dossier)), canaux: s.canaux.map { |c| canal(c) } }
      end,
      directs: m.read_directs.map { |d| direct(d) },
      # Les canaux des projets archivés : la colonne ne les montre que pendant
      # une recherche, ou quand l'un d'eux est ouvert (v1, `_sommaire`).
      archives: m.archives.map { |c| canal(c) },
      aucun_canal: m.canaux.empty?,
      aucun_direct: m.directs.empty?,
      gardes_a_traiter: m.gardes_a_traiter,
      fils_non_lus: m.fils.liste.any? ? m.fils.non_lus : nil
    }
  end

  # Le salon d'un projet (`recording` du Campfire, déjà résolu par l'appelant).
  def salon(recording, avant: nil)
    rows = recording.recordable.lines
    threshold = avant ? nil : CampfireRead.read_at_for(user: @user, campfire: recording.recordable)
    { conversation: channel_header(recording), **fenetre(rows, with_actions(rows.dans_le_flux), avant, threshold) }
  end

  # « Voir tous les fichiers » (`pings/files`) : les fichiers des messages de
  # la conversation, réponses de fil comprises, le plus récent d'abord ; chacun
  # dit d'où il vient, pour y mener.
  def ping_files(conversation)
    records = ActiveStorage::Attachment.where(record_type: "PingMessage", name: "files", record_id: conversation.ping_messages.select(:id))
                                      .includes(:blob, record: :creator).order(created_at: :desc, id: :desc)
    {
      conversation: ping_header(conversation),
      fichiers: records.map do |a|
        m = a.record
        fichier(a).merge(created_at: a.created_at, message_id: m.id, fil_racine_id: m.thread_parent_id,
                         dans_le_flux: m.dans_le_flux?, auteur: m.creator && { id: m.creator.id, name: m.creator.full_name })
      end
    }
  end

  def ping(conversation, avant: nil)
    messages = conversation.ping_messages
    threshold = avant ? nil : conversation.last_read_at_for(@user)
    { conversation: ping_header(conversation), **fenetre(messages, with_actions(messages.dans_le_flux), avant, threshold) }
  end

  # Le panneau d'un fil (#1444), comme `messagerie/_panneau_fil` : la racine,
  # cherchée DANS cette conversation (un id d'ailleurs est un 404, une réponse
  # ouvre le fil de sa racine), ses réponses dans l'ordre, et si je le suis.
  # « Ne plus suivre » n'est offert qu'à qui le fil concerne (il l'a démarré,
  # y a répondu, ou a cessé de le suivre) : les autres n'en reçoivent rien.
  def fil(container, root_id)
    channel = container.is_a?(Recording)
    messages = channel ? container.recordable.lines : container.ping_messages
    root = with_actions(messages).find(root_id).thread_root
    answers = with_actions(root.thread_replies).to_a
    LinkPreviewing.preload!([ root, *answers ])
    follows = root.tracked_by?(@user)
    {
      conversation: channel ? channel_header(container) : ping_header(container),
      racine: message(root),
      reponses: answers.map { |r| message(r) },
      suivi: follows,
      concerne: !follows || root.creator_id == @user.id || answers.any? { |r| r.creator_id == @user.id }
    }
  end

  # La vue « Fils » (`messagerie/fils`) : les fils que je suis, le plus
  # récemment actif d'abord, avec leurs non-lus. Un fil dont le canal n'est
  # plus dans ma colonne se tait, comme en v1.
  def fils
    m = MessagingHub.new(user: @user, hub: @hub)
    m.fils.liste.filter_map do |f|
      r = f.racine
      if r.is_a?(CampfireLine)
        channel = m.channel_recording(r.campfire_id) or next
        venue = { lieu: "canal", conversation_id: channel.id, nom: m.nom_du_canal(r.campfire_id) }
      else
        conversation = m.conversation(r.ping_conversation_id) or next
        venue = { lieu: "direct", conversation_id: conversation.id, nom: conversation.title_for(@user) }
      end
      { **venue, racine_id: r.id, auteur: r.creator && { id: r.creator_id, name: r.creator.full_name },
        auteur_court: r.creator&.display_name, extrait: r.body.to_s.squish.truncate(140),
        reponses: r.thread_replies_count, derniere: f.derniere, non_lus: f.non_lus }
    end
  end

  def message(m)
    author = m.creator || (m.respond_to?(:chatbot) ? m.chatbot : nil)
    {
      id: m.id,
      corps: m.body.to_s,
      # Le corps tel que la v1 le rend (`chat_rich_body` / `chat_body`) : HTML
      # assaini par ActionText ou échappé, liens dans un nouvel onglet,
      # @mentions et @canal surlignés. Le seul HTML que l'écran injecte.
      corps_html: corps_html(m),
      auteur: author && { id: (m.creator_id || author.id), name: author.is_a?(User) ? author.full_name : author.name },
      mien: m.creator_id.present? && m.creator_id == @user.id,
      created_at: m.created_at,
      reponses: m.thread_replies_count.to_i,
      # Une réponse de fil « envoyée aussi dans le canal » : l'auteur de la racine.
      fil_de: m.thread_parent && (m.thread_parent.creator&.full_name),
      fil_racine_id: m.thread_parent_id,
      # Le résumé sous une racine de fil (`_resume_fil`) : les derniers
      # répondants et l'heure de la dernière réponse.
      derniers_repondants: m.thread_replies_count.to_i.positive? ? m.derniers_repondants.map { |u| { id: u.id, name: u.full_name } } : [],
      derniere_reponse_at: m.last_thread_reply_at,
      # « Gardé de côté » : ma marque à traiter sur ce message (pour moi seul).
      garde_id: gardes[[ m.class.name, m.id ]],
      # Les fichiers et la note vocale, comme `shared/chat_file` et
      # `shared/voice_note` : la même adresse durable que la v1 (un message
      # ancien chargé par `?before=` n'est jamais relu, son image doit tenir).
      fichiers: files_of(m).map { |a| fichier(a) },
      note_vocale: m.voice_note.attached? ? note_vocale(m.voice_note) : nil,
      **gestes(m)
    }
  end

  # Renommer un canal : membre du projet ou admin du hub (`tools#update`),
  # sur un projet qui n'est pas archivé.
  def renamable_channel?(recording)
    project = recording.bucket
    !project.archived? && (project.members.include?(@user) || admin_du_hub?)
  end

  # Supprimer un canal : son créateur ou un admin du hub, sur un projet qui
  # n'est pas archivé (créateur ou admin du hub).
  def deletable_channel?(recording)
    !recording.bucket.archived? && (recording.creator_id == @user.id || admin_du_hub?)
  end

  MAX_SEARCH = 50

  # La recherche dans une conversation : les messages qui contiennent TOUS les mots
  # tapés, accents et casse ignorés, les plus récents d'abord.
  def recherche(reach, mots:, de: nil)
    mots = mots.to_s.split.first(8)
    authors = User.where(id: reach.select(:creator_id)).sort_by { |u| u.display_name.to_s.downcase }
    author = authors.find { |u| u.id.to_s == de.to_s }
    found =
      if mots.empty? then []
      else
        t = mots.reduce(reach) { |scope, word| scope.search(word) }
        t = t.where(creator_id: author.id) if author
        t.includes(:creator).order(created_at: :desc, id: :desc).limit(MAX_SEARCH).to_a
      end
    {
      auteurs: authors.map { |u| { id: u.id, name: u.full_name } },
      # Les mots cherchés, que le client surligne dans `extrait` (v1 : <mark>).
      mots: mots,
      resultats: found.map do |m|
        { id: m.id, extrait: MessagingHub::Excerpt.fenetre(m.body, mots), created_at: m.created_at, fil_racine_id: m.thread_parent_id,
          # Une réponse de fil envoyée aussi dans le canal s'ouvre dans le canal, au message (v1).
          dans_le_flux: m.dans_le_flux?,
          auteur: m.creator && { id: m.creator_id, name: m.creator.full_name } }
      end,
      plafond: found.size >= MAX_SEARCH
    }
  end

  private

  def channel_header(recording)
    project = recording.bucket
    writing = !project.archived? && ProjectWriteGuarded.writable?(project, @user)
    writings[recording.recordable_id] = writing
    names = Recording.where(recordable_type: "Campfire", bucket_id: project.id, status: "active").count > 1
    {
      lieu: "canal", id: recording.id,
      nom: names ? "#{project.name} · #{recording.title}" : project.name,
      projet: { id: project.id, name: project.name },
      archive: project.archived?,
      lecture_seule: !writing,
      # La sourdine n'est pas offerte sur un canal archivé (on n'y écrit plus).
      sourdine: ChannelMute.muted?(@user, recording.recordable),
      favori: ChannelFavorite.favorite?(@user, recording.recordable),
      # Le nom du salon seul (sans le projet), et ce que je peux en faire.
      nom_du_canal: recording.title.to_s,
      renommable: renamable_channel?(recording),
      supprimable: deletable_channel?(recording)
    }
  end

  def ping_header(conversation)
    {
      lieu: "direct", id: conversation.id, nom: conversation.title_for(@user), projet: nil,
      archive: false, lecture_seule: false,
      sourdine: ChannelMute.muted?(@user, conversation),
      favori: ChannelFavorite.favorite?(@user, conversation),
      groupe: conversation.group?,
      # Le nom posé (vide : la conversation s'appelle par ses participants).
      nom_du_groupe: conversation.name.to_s,
      participants: (conversation.participants - [ @user ]).map { |u| personne(u) },
      # L'image du groupe (ISC-71), réduite comme le visage de la v1.
      couverture: couverture(conversation)
    }
  end

  def couverture(conversation)
    return nil unless conversation.cover.attached? && conversation.cover.variable?

    Rails.application.routes.url_helpers.rails_representation_path(conversation.cover.variant(resize_to_fill: [ 96, 96 ]), only_path: true)
  end

  def with_actions(reach)
    if reach.klass == CampfireLine
      reach.includes(:creator, :chatbot, *ACTIONS, attachment_attachment: :blob, voice_note_attachment: :blob,
                      thread_parent: :creator, thread_replies: :creator, reply_to: %i[creator chatbot],
                      campfire: { recording: :bucket })
    else
      reach.includes(:creator, *ACTIONS, voice_note_attachment: :blob, files_attachments: :blob,
                      thread_parent: :creator, thread_replies: :creator, reply_to: :creator)
    end
  end

  # Mes marques « à traiter », comme le menu v1 (`messages_gardes`) : une
  # marque traitée ne compte plus, et « Garder de côté » la remet à traiter.
  def gardes
    @guards ||= SavedMessage.open.where(user: @user, hub: @hub).pluck(:message_type, :message_id, :id).to_h { |type, id, guard| [ [ type, id ], guard ] }
  end

  # Ce qu'on peut faire d'un message, et ce qui s'y est déjà fait. Aucun droit
  # n'est écrit ici : chacun est le prédicat que lisent le menu ··· de la v1 et
  # ses contrôleurs (`CampfireLine#editable_by?` / `#destroyable_by?`,
  # `PingMessage#owned_by?`, `Boost#removable_by?`), borné par l'écriture dans
  # la conversation (salon d'un projet archivé, ou qu'on ne fait que lire).
  # Supprimer reste permis dans un salon archivé, comme en v1 : la garde du
  # modèle ne refuse que l'écriture, et seul un non-membre n'y supprime rien.
  def gestes(m)
    row = m.is_a?(CampfireLine)
    writing = row ? writing?(m) : true
    at_me = row ? m.editable_by?(@user) : m.owned_by?(@user)
    {
      boosts: m.boosts.map do |b|
        { id: b.id, contenu: b.content, auteur: { id: b.booster_id, name: b.booster.full_name }, mien: b.removable_by?(@user) }
      end,
      reponse_a: quote(m),
      editable: writing && at_me,
      # Ce que l'éditeur recharge pour modifier : le HTML STOCKÉ (pas le rendu,
      # dont les attributs de lien reviendraient en base), assaini.
      corps_edition: writing && at_me ? corps_edition(m) : nil,
      destroyable: row ? supprimable?(m, at_me) : at_me,
      apercus: m.visible_previews.map do |a|
        { url: a.url, titre: a.title, site: a.displayed_site_name, description: a.description.presence,
          image: a.image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(a.image, disposition: "inline", only_path: true) : nil }
      end,
      apercu_masquable: writing && at_me
    }
  end

  # La citation d'une réponse, comme `_reply_quote` (ping) et `_line` (salon) :
  # l'auteur par son prénom (`display_name`) et quatre-vingts signes. Seulement
  # si le message cité est dans la MÊME conversation : une citation stockée
  # avant que la porte v1 la borne ne fait pas lire un ping d'ailleurs.
  def quote(m)
    cite = m.reply_to
    return nil if cite.nil?

    row = m.is_a?(CampfireLine)
    return nil unless row ? cite.campfire_id == m.campfire_id : cite.ping_conversation_id == m.ping_conversation_id

    author = cite.creator || (row ? cite.chatbot : nil)
    excerpt = row ? ApplicationController.helpers.chat_line_excerpt(cite) : cite.body.to_s.truncate(80)
    { id: cite.id, auteur: author&.display_name, extrait: excerpt }
  end

  def corps_html(m)
    if m.rich_body?
      rendered.chat_rich_body(m).to_s
    elsif m.body.present?
      rendered.chat_body(m.body, mention_handles: rendered.recorded_mention_handles(m), mention_people: rendered.recorded_mention_people(m)).to_s
    end
  end

  def corps_edition(m)
    return rendered.chat_edit_prefill(m).to_s unless m.rich_body?

    rendered.sanitize(m.rich_body.body.to_html, tags: EDITION_TAGS, attributes: %w[href]).to_s
  end

  # Les helpers de la v1 (formatage du chat, fiche d'une personne) hors d'une
  # requête d'écran : un contexte de vue d'`ApplicationController`.
  def rendered
    @rendered ||= ApplicationController.new.tap do |c|
      c.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    end.view_context
  end

  def writings = (@writings ||= {})

  def writing?(row)
    writings.fetch(row.campfire_id) do
      project = row.campfire.bucket
      writings[row.campfire_id] = !project.archived? && ProjectWriteGuarded.writable?(project, @user)
    end
  end

  # `destroyable_by?` d'un message d'autrui ne dépend que du lecteur et du hub
  # du salon : sa réponse vaut pour toutes les lignes d'autrui du même salon.
  def supprimable?(row, at_me)
    project = row.campfire.bucket
    return false unless ProjectWriteGuarded.writable?(project, @user)
    return row.destroyable_by?(@user) if at_me

    @delete_others ||= {}
    @delete_others.fetch(row.campfire_id) { @delete_others[row.campfire_id] = row.destroyable_by?(@user) }
  end

  # Sans `avant` : le premier écran. Avec : la page juste avant ce message,
  # cherché DANS ce canal (un id d'ailleurs est un 404).
  def fenetre(base, reach, before, threshold)
    table = base.klass.quoted_table_name
    order = Arel.sql("#{table}.created_at DESC, #{table}.id DESC")
    if before
      landmark = base.find(before)
      rows = reach.where("(#{table}.created_at, #{table}.id) < (?, ?)", landmark.created_at, landmark.id)
                     .order(order).limit(FORMER_PAGE + 1).to_a.reverse
      more = rows.size > FORMER_PAGE
      rows = rows.last(FORMER_PAGE)
      LinkPreviewing.preload!(rows)
      return { messages: rows.map { |l| message(l) }, plus_anciens: more, frontiere_id: nil }
    end

    rows = reach.order(order).limit(FIRST_SCREEN + FORMER_PAGE + 1).to_a.reverse
    boundary = PingConversation.new.unread_boundary_id(messages: rows, since: threshold, viewer: @user)
    keep = FIRST_SCREEN
    if boundary && (index = rows.index { |l| l.id == boundary })
      keep = [ keep, rows.size - index + 5 ].max
    end
    more = rows.size > keep
    rows = rows.last(keep)
    LinkPreviewing.preload!(rows)
    { messages: rows.map { |l| message(l) }, plus_anciens: more, frontiere_id: boundary }
  end

  # Une ligne de salon porte UN fichier (`attachment`), un message direct
  # plusieurs (`files`), comme en v1.
  def files_of(m)
    if m.respond_to?(:attachment)
      m.attachment.attached? ? [ m.attachment ] : []
    else
      m.files.attachments.to_a
    end
  end

  def fichier(a)
    type = a.content_type.to_s
    {
      id: a.id, nom: a.filename.to_s, type: type, taille: a.byte_size,
      genre: kind_of(type),
      url: adresse(a.blob, "inline"),
      telechargement: adresse(a.blob, "attachment")
    }
  end

  def note_vocale(a)
    { url: adresse(a.blob, "inline"), type: a.content_type.to_s, taille: a.byte_size }
  end

  def kind_of(type)
    return "image" if type.start_with?("image/")
    return "pdf" if type == "application/pdf"
    return "video" if type.start_with?("video/")
    return "audio" if type.start_with?("audio/")

    "fichier"
  end

  # L'adresse d'un fichier, comme `rails_blob_path` des vues v1 : durable.
  def adresse(blob, layout)
    Rails.application.routes.url_helpers.rails_blob_path(blob, disposition: layout, only_path: true)
  end

  def canal(c, court: false)
    { lieu: "canal", id: c.recording.id, nom: court ? c.recording.title : c.nom, projet_id: c.project.id,
      non_lus: c.unread, sourdine: c.sourdine, favori: c.favori }
  end

  def direct(d)
    conv = d.conversation
    { lieu: "direct", id: conv.id, nom: conv.title_for(@user), groupe: conv.group?,
      participants: (conv.participants - [ @user ]).map { |u| personne(u) },
      couverture: couverture(conv), non_lus: d.unread, sourdine: d.sourdine, favori: d.favori }
  end

  # Une personne d'un message direct, avec sa pastille « en ligne » (v1 :
  # `messagerie/_sommaire`, `User#en_ligne?`).
  def personne(u)
    { id: u.id, name: u.full_name, en_ligne: u.en_ligne? }
  end

  def admin_du_hub?
    return @hub_admin if defined?(@hub_admin)

    @hub_admin = Membership.exists?(user_id: @user.id, hub_id: @hub.id, role: "admin")
  end

  # Même couleur que la pastille du dossier en v1 (`DashboardHelper#folder_color`).
  def folder_color(folder) = folder.color.to_s.start_with?("#") ? folder.color : "#5b5781"
end
