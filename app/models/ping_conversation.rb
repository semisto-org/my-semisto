class PingConversation < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  has_many :ping_participants, dependent: :destroy
  has_many :participants, through: :ping_participants, source: :user
  has_many :ping_messages, dependent: :destroy
  has_many :nova_usage_events, dependent: :nullify # ISC-105 (keep cost record if ping deleted)
  has_one_attached :cover # ISC-71 (group cover image)

  # Find or create the conversation for an exact set of users in a hub (1:1 or
  # group — ISC-60). An exact-set match keeps DMs idempotent — but only among
  # ACTIVE conversations: an archived ping is irreversible, so re-pinging the same
  # people must start a fresh conversation, never resurrect the archived one
  # (ISC-73: archive irréversible, reprise = nouveau ping).
  def self.one_on_one(hub:, users:)
    uids = users.map(&:id).uniq.sort
    existing = hub.ping_conversations.active.includes(:ping_participants).find { |c| c.ping_participants.map(&:user_id).sort == uids }
    return existing if existing

    conversation = hub.ping_conversations.create!
    users.uniq.each { |u| conversation.ping_participants.create!(user: u) }
    conversation
  end

  def group? = name.present? || participants.size > 2

  def title_for(user)
    return name if name.present?
    (participants - [ user ]).map(&:display_name).join(", ").presence || "Conversation"
  end

  def add_participant!(user) = ping_participants.find_or_create_by!(user: user)
  def remove_participant!(user) = ping_participants.where(user: user).destroy_all

  scope :active, -> { where(archived_at: nil) }

  def archived? = archived_at.present?

  # Archive removes the conversation for everyone — irreversible (article 1074, ISC-73).
  def archive! = update!(archived_at: Time.current)

  # Read/unread (ISC-74).
  #
  # #1261 (ISC-1316) — LIRE ÉTEINT LA BOULE DANS LES AUTRES ONGLETS. La
  # diffusion vit ICI et pas dans les contrôleurs : `last_read_at` bouge par
  # cette seule méthode (`pings#show`, `pings#quick_reply`, et ce qui viendra),
  # et une rediffusion recopiée à chaque appelant est une rediffusion qu'on
  # oublie au troisième. Elle ne part que si une ligne a bougé — marquer lue une
  # conversation dont on n'est pas participant ne doit réveiller personne.
  def mark_read_for(user)
    touchees = ping_participants.where(user: user).update_all(last_read_at: Time.current)
    Notification.broadcast_count_to(user, hub) if touchees.positive?
    touchees
  end

  # ── #871 — la frontière des « nouveaux messages » ────────────────────────────
  #
  # Le seuil de lecture d'une personne, tel qu'il est AVANT tout marquage. Le
  # piège de cette fonctionnalité tient en une ligne : `mark_read_for` écrase
  # `last_read_at`. Lu après l'ouverture, le seuil vaut « maintenant » et le
  # séparateur ne peut PLUS jamais s'afficher. Les contrôleurs capturent donc
  # cette valeur avant d'ouvrir — c'est la raison d'être de cette méthode.
  def last_read_at_for(user) = ping_participants.find_by(user: user)&.last_read_at

  # L'id du message devant lequel poser le trait, ou `nil` s'il n'y a rien à
  # séparer. `messages` est la fenêtre RÉELLEMENT affichée (le panneau n'en
  # montre que trente) : le trait marque une frontière dans ce qu'on voit, il
  # n'annonce pas ce qu'on ne voit pas.
  #
  # Deux cas rendent `nil`, et ce sont des décisions, pas des oublis :
  #   • aucun message postérieur au seuil qui ne soit pas de nous — nos propres
  #     messages ne nous sont pas « nouveaux » (critère de l'issue) ;
  #   • le premier message nouveau est le PREMIER de la fenêtre : un trait posé
  #     au-dessus de tout ne sépare rien. C'est le cas d'une conversation jamais
  #     ouverte, où « tout est nouveau » se dit déjà par le jeton en gras.
  def unread_boundary_id(messages:, since:, viewer:)
    return nil if since.nil?

    ordonnes = messages.sort_by(&:created_at)
    index = ordonnes.index { |m| m.created_at > since && m.creator_id != viewer.id }
    return nil if index.nil? || index.zero?

    ordonnes[index].id
  end

  def unread_for?(user)
    part = ping_participants.find_by(user: user)
    return false unless part
    ping_messages.dans_le_flux.where.not(creator_id: user.id)
                 .where("created_at > ?", part.last_read_at || Time.at(0)).exists?
  end

  # ── #1056 — COMBIEN de messages attendent, pour TOUTE une rangée, en UNE requête ─
  #
  # Le jeton de ping portait jusqu'ici un booléen (`unread_for?`) et, pour seul
  # chiffre, le nombre de participants. Le chiffre qui appelle le clic est
  # l'autre : combien de messages nous attendent. Le calculer conversation par
  # conversation coûterait deux requêtes par jeton — `unread_for?` en fait déjà
  # autant, et la rangée en montre jusqu'à vingt.
  #
  # On agrège donc : une jointure sur NOTRE ligne de participation (c'est elle
  # qui porte le seuil de lecture, différent pour chaque conversation), un
  # `GROUP BY`, un seul aller-retour quel que soit le nombre de jetons. Les
  # conversations sans rien de neuf n'apparaissent pas dans le résultat — d'où
  # le `.to_i` sur la lecture côté vue, qui rend 0 pour une clé absente.
  #
  # Nos propres messages ne nous sont pas « non lus » : c'est la même règle que
  # `unread_for?` et que le séparateur de #871, écrite une troisième fois ici
  # parce que SQL ne sait pas appeler du Ruby — pas parce qu'elle diverge.
  def self.unread_message_counts_for(user, conversations)
    ids = conversations.map(&:id)
    return {} if user.nil? || ids.empty?

    PingMessage
      .joins("INNER JOIN ping_participants ON ping_participants.ping_conversation_id = ping_messages.ping_conversation_id")
      .where(ping_conversation_id: ids)
      .dans_le_flux # #1444 — une réponse restée dans son fil n'est pas un non-lu de la conversation
      .where(ping_participants: { user_id: user.id })
      .where.not(ping_messages: { creator_id: user.id })
      .where("ping_participants.last_read_at IS NULL OR ping_messages.created_at > ping_participants.last_read_at")
      .group("ping_messages.ping_conversation_id")
      .count
  end

  # Les conversations ACTIVES de CE hub où la personne participe. Le scope
  # existait en trois exemplaires — `NotificationsSidebar#sidebar_pings`,
  # `PingsController#my_conversations`, `PingMessage.visible_to` — et #1261 en
  # aurait écrit un quatrième pour son compteur. Il est nommé une fois ici.
  scope :for_participant, ->(user, hub) {
    next none if user.nil? || hub.nil?

    where(hub: hub).active.joins(:ping_participants).where(ping_participants: { user_id: user.id })
  }

  # #1261 (ISC-1312/1314) — COMBIEN de messages de ping attendent cette personne
  # dans CE hub, toutes conversations confondues. C'est le nombre que porte la
  # boule rouge de la My Bar.
  #
  # La mesure n'est pas réécrite : c'est `unread_message_counts_for`, celle des
  # jetons de la rangée, appliquée à toutes les conversations du hub au lieu des
  # vingt que la barre montre. D'où la garantie qui compte — la boule ne peut
  # jamais dire moins que ce que les jetons montrent, et nos propres messages en
  # sont exclus par la même clause SQL, pas par une seconde copie de la règle.
  #
  # `select(:id)` : la liste des conversations ne sert qu'à borner l'agrégat, on
  # ne ramène pas leurs colonnes pour les jeter.
  def self.total_unread_for(user, hub)
    return 0 if user.nil? || hub.nil?

    # #1447 — une conversation en sourdine n'allume plus rien.
    conversations = for_participant(user, hub).where.not(id: ChannelMute.where(user_id: user.id, channel_type: "PingConversation").select(:channel_id))
    unread_message_counts_for(user, conversations.select(:id)).values.sum
  end
end
