# ── #1263 (ISC-1328→1331) — CE QUI M'ATTEND, EN UN SEUL OBJET ────────────────
#
# Troisième et dernière tranche « transition Slack → Terranova ». #1261 a fait
# compter les pings, #1262 les salons ; la pastille de l'en-tête sait donc qu'il
# y a du nouveau, et la My Bar dit combien de pings. Mais l'ACCUEIL, là où tout
# le monde arrive le matin, n'en montrait rien. Michael, le 2026-09-16 : « sur
# la home de Terranova, on pourrait voir les pings/chats à consulter, qui
# seraient affichés sous le lien vers le QG du hub. »
#
# CET OBJET NE MESURE RIEN DE NEUF. Les deux mesures existent et font autorité :
# `PingConversation.unread_message_counts_for` (#1056) et
# `Campfire.unread_line_counts_for` (#1262). Un second comptage à côté d'elles
# aurait fini par dire autre chose que la boule et que les points des tuiles —
# c'est exactement le défaut qu'ISC-1312 a soldé pour trois surfaces.
#
# IL EST MÊME LE CHEMIN DE `UnreadTally` EN REQUÊTE (voir
# `ApplicationController#reading_queue`) : les deux agrégats qu'il tient sont,
# terme à terme, ceux dont `UnreadTally` prend la somme. La section « À lire » de
# l'accueil coûte donc ZÉRO requête de plus que la page d'avant — le critère
# ISC-1331 (« au plus deux ») est tenu par la réutilisation, pas par l'économie.
#
# DEUX ÉTAGES, et c'est délibéré :
#   • les COMPTES (`ping_counts`, `chat_counts`) sont calculés à la construction
#     — le lanceur d'en-tête en a besoin sur toutes les pages ;
#   • les LIGNES (`pings`, `chats` : visage, titre, extrait, heure) sont
#     PARESSEUSES — seul l'accueil les demande, et une page de projet n'a aucune
#     raison de payer huit extraits qu'elle n'affichera pas.
class ReadingQueue
  # Huit lignes par liste, puis « et N autres… ». Au-delà, la file cesse d'être
  # une file : on ne lit plus, on trie — et trier, c'est le travail de la barre
  # latérale (pings) et de l'écran du projet (salons).
  LIMITE = 8
  # 90 caractères : l'extrait dit DE QUOI il s'agit, il ne remplace pas
  # l'ouverture. (`push_excerpt` en garde 120, mais une notification système n'a
  # pas huit lignes empilées sous elle.)
  EXTRAIT = 90

  # Une ligne de la file. `Struct` et non `Data` : la vue lit, personne n'écrit,
  # et le reste du dépôt parle `Struct`.
  PingRow = Struct.new(:conversation, :count, :author, :excerpt, :at, keyword_init: true)
  ChatRow = Struct.new(:campfire, :recording, :project, :count, :author, :excerpt, :at, keyword_init: true)

  attr_reader :user, :hub, :ping_counts, :chat_counts

  # Hors requête comme en requête : on ne sait rien, on mesure tout — même
  # patron que `UnreadTally.for`.
  def self.for(user, hub)
    return new if user.nil? || hub.nil?

    new(user: user, hub: hub,
        # #1447 — un canal en sourdine ne s'invite ni dans « À lire » ni dans
        # les pastilles : il est retiré ici, à la source du compte.
        ping_counts: PingConversation.unread_message_counts_for(
          user, PingConversation.for_participant(user, hub)
                                .where.not(id: ChannelMute.where(user_id: user.id, channel_type: "PingConversation").select(:channel_id))
                                .select(:id)
        ),
        chat_counts: Campfire.unread_line_counts_for(user, Campfire.ids_for_member(user, hub) - ChannelMute.ids_for(user, "Campfire").to_a))
  end

  def initialize(user: nil, hub: nil, ping_counts: {}, chat_counts: {})
    @user = user
    @hub = hub
    @ping_counts = ping_counts
    @chat_counts = chat_counts
  end

  # Les trois composantes du non-lu, dérivées des MÊMES agrégats — jamais
  # recalculées. `pings` est la somme de `unread_message_counts_for` et `chats`
  # celle de `unread_line_counts_for`, c'est-à-dire mot pour mot ce que font
  # `PingConversation.total_unread_for` et `Campfire.total_unread_for`.
  def tally
    UnreadTally.new(notifications: user ? Notification.unread_count_for(user, hub) : 0,
                    pings: ping_counts.values.sum,
                    chats: chat_counts.values.sum)
  end

  def any? = ping_counts.any? || chat_counts.any?

  # Le compteur de l'en-tête de section : le nombre de LIGNES qui attendent —
  # les conversations qui ont du non-lu, plus les salons qui ont du nouveau. Pas
  # la somme des messages : un « 47 » au-dessus de trois lignes ne dirait plus
  # ce qu'il y a à faire, et les nombres par ligne sont déjà là, dans les boules.
  def count = ping_counts.size + chat_counts.size

  def pings = @pings ||= build_pings
  def chats = @chats ||= build_chats

  def pings_extra = ping_counts.size - pings.size
  def chats_extra = chat_counts.size - chats.size

  # v2 (`GET /api/v1/my/reading-queue`) : la même file, en JSON, pour le bloc « À lire » de l'écran
  # Projets React. Rien n'est recompté : ce sont les lignes et les compteurs de la v1, avec les mêmes
  # règles (sourdine retirée à la source, huit lignes par liste, extrait de 90 caractères sans jamais le
  # contenu d'une pièce jointe). `id` d'une conversation = celui de la conversation ; `id` d'un salon =
  # celui de son RECORDING, les deux que la Messagerie React attend.
  def as_json(*)
    {
      hub: hub && { id: hub.id, name: hub.name },
      total: count,
      conversations: pings.map { |l| ligne_conversation(l) },
      conversations_autres: pings_extra,
      salons: chats.map { |l| ligne_salon(l) },
      salons_autres: chats_extra
    }
  end

  private

  def ligne_conversation(ligne)
    conv = ligne.conversation
    { id: conv.id, nom: conv.title_for(user), groupe: conv.group?,
      participants: (conv.participants - [ user ]).map { |u| { id: u.id, name: u.full_name } },
      couverture: couverture(conv), non_lus: ligne.count,
      auteur: ligne.author&.display_name, extrait: ligne.excerpt, at: ligne.at.iso8601 }
  end

  def ligne_salon(ligne)
    { id: ligne.recording.id, projet: { id: ligne.project.id, name: ligne.project.name }, non_lus: ligne.count,
      auteur: ligne.author&.display_name, extrait: ligne.excerpt, at: ligne.at.iso8601 }
  end

  # L'image d'un groupe, réduite comme le visage de la v1 (même règle que la Messagerie).
  def couverture(conversation)
    return nil unless conversation.cover.attached? && conversation.cover.variable?

    Rails.application.routes.url_helpers.rails_representation_path(conversation.cover.variant(resize_to_fill: [ 96, 96 ]), only_path: true)
  end

  # ── Les pings ───────────────────────────────────────────────────────────────
  #
  # UNE requête pour les derniers messages de TOUTES les conversations à lire
  # (`DISTINCT ON`, la primitive PostgreSQL faite pour « la dernière ligne par
  # groupe »), et seulement ensuite les huit conversations retenues. L'ordre —
  # « dernier message décroissant » — sort de cette même requête : on ne relit
  # pas `conversations.updated_at`, qui bouge aussi pour un renommage.
  def build_pings
    return [] if ping_counts.empty?

    derniers = PingMessage.where(ping_conversation_id: ping_counts.keys).dans_le_flux
                          .select(Arel.sql("DISTINCT ON (ping_messages.ping_conversation_id) ping_messages.*"))
                          .order(Arel.sql("ping_messages.ping_conversation_id, ping_messages.created_at DESC"))
                          .includes(:creator).to_a
                          .sort_by { |m| -m.created_at.to_f }
                          .first(LIMITE)

    # #869 — le visage d'une conversation lit `participants` ET `cover` : sans
    # ces préchargements, huit lignes feraient seize requêtes de plus.
    conversations = PingConversation.where(id: derniers.map(&:ping_conversation_id))
                                    .includes(:participants, ping_participants: :user)
                                    .with_attached_cover.index_by(&:id)

    derniers.filter_map do |message|
      conversation = conversations[message.ping_conversation_id]
      next unless conversation

      PingRow.new(conversation: conversation, count: ping_counts[conversation.id].to_i,
                  author: message.creator, excerpt: extrait(message.body), at: message.created_at)
    end
  end

  # ── Les salons ──────────────────────────────────────────────────────────────
  #
  # Même patron, même garantie (ISC-1330 : « les extraits des 8 salons viennent
  # d'UNE requête »). L'auteur d'une ligne peut être un chatbot — `author` le
  # sait déjà (`CampfireLine#author`), on ne rejoue pas la règle ici.
  def build_chats
    return [] if chat_counts.empty?

    dernieres = CampfireLine.where(campfire_id: chat_counts.keys).dans_le_flux
                            .select(Arel.sql("DISTINCT ON (campfire_lines.campfire_id) campfire_lines.*"))
                            .order(Arel.sql("campfire_lines.campfire_id, campfire_lines.created_at DESC"))
                            .includes(:creator, :chatbot).to_a
                            .sort_by { |l| -l.created_at.to_f }
                            .first(LIMITE)

    # La ligne montre la pastille du PROJET : son image (ActiveStorage) et son
    # pôle (la couleur du repli) sont préchargés, sinon huit lignes = huit
    # requêtes d'attachement. `recording` sert aussi de destination du clic —
    # `campfire_path` prend l'id du RECORDING, pas celui du salon.
    salons = Campfire.where(id: dernieres.map(&:campfire_id))
                     .includes(recording: { bucket: [ :pole, { icon_attachment: :blob } ] })
                     .index_by(&:id)

    dernieres.filter_map do |ligne|
      salon = salons[ligne.campfire_id]
      recording = salon&.recording
      projet = recording&.bucket
      next if projet.nil?

      ChatRow.new(campfire: salon, recording: recording, project: projet,
                  count: chat_counts[salon.id].to_i, author: ligne.author,
                  excerpt: extrait(ligne.body), at: ligne.created_at)
    end
  end

  # L'extrait, ou `nil` quand il n'y a pas de texte — et c'est la règle de
  # `push_excerpt` : le contenu d'une pièce jointe ou d'une note vocale ne fuit
  # JAMAIS dans un aperçu. La vue écrit alors « a partagé un fichier ».
  def extrait(texte)
    propre = texte.to_s.squish
    propre.presence&.truncate(EXTRAIT)
  end
end
