class PingMessage < ApplicationRecord
  # #801 — la recherche globale atteint les pings. Même vocabulaire que partout :
  # insensible à la casse et aux accents.
  include AccentInsensitive

  include HasVoiceNote # voice note (#32)

  belongs_to :ping_conversation
  belongs_to :creator, class_name: "User"
  belongs_to :reply_to, class_name: "PingMessage", optional: true # ISC-67
  has_many :boosts, as: :boostable, dependent: :destroy           # ISC-69
  has_many :mentions, as: :mentionable, dependent: :destroy       # ISC-65 (@mentions)
  has_many :saved_messages, as: :message, dependent: :delete_all  # 2026-11-04 — « Garder de côté »
  include MentionScan # le scan partagé avec le Campfire (it. 5) — un seul vocabulaire de citation
  include ApercuDeLien # #1445 — l'aperçu riche du premier lien
  include FilDeDiscussion # #1444 — les fils de discussion
  has_many_attached :files                                        # ISC-65 (attachments)

  # Un ping EST un chat (leur art. 1074 : même écran que le Campfire, juste
  # privé) — même mécanique de corps riche que CampfireLine (#597), à la lettre :
  # le riche vit dans ActionText À CÔTÉ du corps texte, jamais à sa place, et se
  # MIROITE en plain dans `body`. C'est ce qui garde tous les lecteurs de `body`
  # en marche sans les toucher : Nova (résumé + déclencheur), la recherche
  # (ILIKE sur body), le scan de @mentions (sync_mentions sur
  # saved_change_to_body — le miroir le déclenche), l'extrait de push, et le
  # salon de la sidebar. Aucun message déjà écrit ne bouge.
  has_rich_text :rich_body, store_if_blank: false
  include PiecesRichesSures # relecture de #24 : les pièces d'un corps riche triées à l'écriture
  before_validation :normalize_rich_body
  before_validation :mirror_rich_body_into_body

  validates :body, presence: true, unless: -> { rich_body? || files.attached? || voice_note.attached? }
  # Une citation ne sort pas de sa conversation : un ping est privé, citer un
  # message d'une autre conversation en ferait lire le texte à ses participants.
  # Vérifié quand la citation change seulement (une retouche d'un message ancien passe).
  validate :citation_dans_la_conversation, if: -> { reply_to_id.present? && will_save_change_to_reply_to_id? }

  # Real-time (ISC-64): prepend on create, replace on edit, remove on delete —
  # so an edit/delete reflects "for everyone" instantly.
  #
  # PREPEND et non append depuis le registre chat (2026-08-17) : le fil est en
  # `column-reverse` comme le Campfire — le PREMIER enfant du DOM se rend EN BAS.
  # Un append poserait le nouveau message tout en HAUT de l'écran.
  #
  # DEUX SURFACES, DEUX DIFFUSIONS (#868). Une conversation se lit à deux
  # endroits — la page pleine et le panneau de la sidebar — et ce n'est pas le
  # même balisage : bulle à 75 % d'un côté, ligne compacte d'un panneau de
  # 320 px de l'autre. Une diffusion unique ne pouvait donc pas servir les deux.
  #
  # Elles diffèrent sur trois points, tous mesurés et tous nécessaires :
  #   — le PARTIEL (`ping_messages/message` vs `ping_messages/compact`) ;
  #   — le SENS (prepend en page pleine, dont le fil est en `column-reverse` ;
  #     append dans le panneau, dont le fil est en ordre naturel) ;
  #   — l'IDENTIFIANT (`ping_message_42` vs `sidebar_ping_message_42`). Le
  #     préfixe n'est pas cosmétique : la sidebar vit sur TOUTES les pages, y
  #     compris `/pings/:id`, donc le même message peut exister deux fois dans
  #     le même document. Sans préfixe, un `replace` n'en toucherait qu'un.
  #
  # Une diffusion dont la cible est absente du document est un non-événement :
  # celle du panneau ne coûte rien à qui lit la page pleine, et l'inverse.
  after_create_commit  :diffuser_creation
  after_update_commit  :diffuser_edition
  after_destroy_commit :diffuser_retrait
  after_create_commit  -> { ping_conversation.touch }

  # Summon Nova when she's a participant (ISC-81/82/86). In a 1:1 ping she answers
  # EVERY message — direct line, no `@nova` required (ISC-81). In a group ping she
  # answers only when `@nova`-mentioned, so she never floods the human conversation
  # (ISC-82, coherent with Campfire). She is never summoned into a ping she isn't
  # part of, and never replies to herself — no eavesdropping, no loops (ISC-86).
  after_create_commit :summon_nova

  # ISC-66 — a ping is inherently DIRECTED: sending one notifies its recipients
  # immediately. This is the most interruptive channel in the app (person-targeted,
  # no work context), the opposite of Campfire's calm coalescing (ISC-18/44).
  #
  # Deliberately NOT a `Notification` row: pings live outside the Recording spine
  # (no bucket, hence `Notification.in_hub` could never reach them) and Basecamp
  # surfaces them in their OWN sidebar section, above notifications — a row here
  # would double-count what the Pings section already shows (ISC-61, art. 1150).
  # The unread state on the conversation is the in-app signal; the push is the
  # interruption. Calm-pipeline guards still apply: mute, "Shhh…", quiet hours.
  after_create_commit :notify_recipients

  # #1261 (ISC-1316/1317) — ET IL ALLUME LA PASTILLE, TOUT DE SUITE.
  #
  # Le seul signal d'arrivée d'un ping était le push navigateur, que la plupart
  # des membres n'ont pas activé : sans lui, un ping restait invisible tant
  # qu'on n'ouvrait pas la barre. Le compteur unifié se diffuse donc à chaque
  # destinataire, sur SON flux — jamais un rendu user-agnostique portant un
  # nombre, qui irait dire à tout le monde le compte d'un seul.
  #
  # AUCUNE garde de calme ici, et c'est la décision d'ISC-1317 : « Chut… », les
  # heures calmes et la sourdine suspendent les INTERRUPTIONS (le push), pas le
  # décompte. Le badge reflète ce que la barre montre — si le jeton est là, la
  # boule le compte. La règle est écrite une fois, en haut de `notify_recipients`
  # pour le push, et nulle part ici.
  after_create_commit :diffuser_les_compteurs

  # ISC-65 — @mentions structurées, recalculées à chaque édition (éditer un message
  # pour retirer un « @Marie » doit retirer la mention, pas la laisser orpheline).
  after_save :sync_mentions, if: :saved_change_to_body?

  def dom_id = "ping_message_#{id}"
  # #799 — HORS PÉRIMÈTRE, et consigné : le droit de suppression d'un admin de hub
  # s'arrête au chat. Un ping est une conversation PRIVÉE entre ses participants ;
  # un admin n'y entre pas, donc il n'y modère pas. Lui donner ce droit
  # supposerait qu'il puisse lire la conversation, ce qui est exactement ce que
  # `mentionable_users` et `PingConversation` refusent partout ailleurs.
  def owned_by?(user) = creator_id == user&.id

  # Recipients of a directed ping notification: every human participant except
  # the author. Nova is excluded — she is summoned, not notified (ISC-81/82).
  # #1444 — une réponse restée dans son fil ne prévient que ceux qui le suivent.
  def notification_recipients
    gens = reponse_de_fil? && !also_in_channel? ? participants_du_fil & ping_conversation.participants.to_a : ping_conversation.participants
    gens.reject { |u| u.ai? || u.id == creator_id }
  end

  # #1444 — voir `FilDeDiscussion`.
  def conteneur_du_fil = ping_conversation_id

  def diffuser_racine = diffuser_edition

  # ISC-65 — les personnes citables dans un ping sont ses PARTICIPANTS, pas le hub
  # entier : un ping est une pièce fermée, mentionner quelqu'un qui n'y est pas
  # n'aurait aucun destinataire et fuiterait l'existence de la conversation.
  def mentionable_users = ping_conversation.participants

  # #798 — le hub de la conversation, pour résoudre les GROUPES cités. Leur
  # expansion reste bornée aux PARTICIPANTS (`mentionable_users`) : citer
  # @jardin-foret dans un ping prévient ceux de ses membres qui sont déjà dans
  # la conversation, et n'y fait entrer personne. Choix Basecamp, et le seul qui
  # tienne — l'inverse ferait d'une citation une invitation.
  def mention_scan_hub = ping_conversation.hub

  # #797 — booster un message de ping PRÉVIENT son auteur, coalescé 3 h comme
  # partout ailleurs. Un ping vit hors spine : sa notification n'a donc pas de
  # recording, et c'est `notifications.hub_id` qui la rend visible dans la
  # sidebar — sans lui, la portée hub l'excluait par sa jointure même.
  #
  # Le pipeline calme est réappliqué à la main ici (sourdine, Shhh…, portée,
  # kind coupé) : `Recording#notify!` le porte, mais il exige un recording.
  def boost!(booster:, content:)
    boost = boosts.create!(booster: booster, content: content)
    notifier_le_boost(booster)
    boost
  end

  # #801 — les messages de ping que JE peux lire : ceux des conversations de CE hub
  # dont je suis PARTICIPANT. Rien d'autre, jamais : un ping est invisible à qui
  # n'y participe pas, et la recherche est un chemin d'accès comme un autre — la
  # laisser plus permissive que l'écran, c'est ouvrir la porte de derrière.
  #
  # C'est aussi la borne de la requête : le filtre tombe sur
  # `ping_conversation_id` (indexé) avant tout `ILIKE`.
  scope :visible_to, ->(user, hub) {
    return none if user.blank?

    conversations = PingConversation.where(hub: hub)
                                    .joins(:ping_participants)
                                    .where(ping_participants: { user_id: user.id })
                                    .select(:id)
    where(ping_conversation_id: conversations)
  }

  scope :search, ->(query) {
    q = query.to_s.strip
    next none if q.blank?

    where(*ilike_unaccent([ "ping_messages.body" ], q))
  }

  # #1445 — l'aperçu du lien est prêt : la ligne se rend à nouveau partout.
  def diffuser_apercu = diffuser_edition

  private

  def diffuser_creation
    # #1444 — une réponse de fil arrive dans le panneau du fil ; dans le flux
    # (et la barre des pings) seulement si elle y est envoyée aussi.
    if reponse_de_fil?
      broadcast_append_to [ thread_parent, :fil ], target: "fil_reponses_#{thread_parent_id}",
                          partial: "ping_messages/message", locals: { message: self, en_fil: true }
      return unless also_in_channel?
    end
    broadcast_prepend_to ping_conversation, target: "ping_messages",
                         partial: "ping_messages/message", locals: { message: self }
    broadcast_append_to  ping_conversation, target: "sidebar_ping_messages",
                         partial: "ping_messages/compact", locals: { message: self }
    # L'état vide vient d'être démenti : sans ce retrait, « Démarre la
    # conversation » resterait affiché au-dessus du message qui l'a démenti.
    # Cible absente après le premier message = non-événement.
    broadcast_remove_to ping_conversation, target: "ping_empty"
    broadcast_remove_to ping_conversation, target: "sidebar_ping_empty"
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :cree)
  end

  def diffuser_edition
    broadcast_replace_to ping_conversation, target: dom_id,
                         partial: "ping_messages/message", locals: { message: self }
    broadcast_replace_to ping_conversation, target: sidebar_dom_id,
                         partial: "ping_messages/compact", locals: { message: self }
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :modifie)
  end

  def diffuser_retrait
    broadcast_remove_to ping_conversation, target: dom_id
    broadcast_remove_to ping_conversation, target: sidebar_dom_id
    if reponse_de_fil? && (racine = PingMessage.find_by(id: thread_parent_id))
      broadcast_remove_to [ racine, :fil ], target: "fil_#{dom_id}"
      racine.diffuser_racine
    end
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :retire)
  end

  def sidebar_dom_id = "sidebar_ping_message_#{id}"

  # Un éditeur riche laissé vide n'est pas vide au sens d'ActiveRecord (Lexxy
  # rend `<p><br></p>`) : ActionText construit quand même l'enregistrement et
  # l'autosave l'insèrerait à chaque note vocale ou fichier envoyé champ vide.
  # Même garde que CampfireLine#normalize_rich_body, pour la même raison mesurée.
  def citation_dans_la_conversation
    errors.add(:reply_to, :invalid) unless reply_to && reply_to.ping_conversation_id == ping_conversation_id
  end

  def normalize_rich_body
    riche = association(:rich_text_rich_body).target
    return unless riche.is_a?(ActionText::RichText)
    return if rich_body?

    riche.mark_for_destruction
  end

  # Le miroir n'écrit QUE quand le riche porte quelque chose : sans ce garde, un
  # boost ou une pièce jointe sur un message ancien écraserait son `body` par la
  # chaîne vide d'un riche inexistant (même leçon que CampfireLine).
  def mirror_rich_body_into_body
    self.body = rich_text_rich_body.to_plain_text.strip if rich_body?
  end

  # Mirrors `Recording#notify!`'s guards so a ping obeys the same social rules as
  # the rest of the app — but without its coalescing: a ping is never batched.
  def notify_recipients
    return if creator&.ai?

    # #1447 — une conversation en sourdine ne pousse plus rien, sauf à qui le
    # message cite nommément.
    sourdine = ChannelMute.user_ids_muting(ping_conversation, notification_recipients)
    cites = mentions.map(&:mentioned_user_id).to_set if sourdine.any?

    notification_recipients.each do |user|
      next if sourdine.include?(user.id) && !cites.include?(user.id)
      next if user.mutes?(creator)
      next if user.notifications_silenced?          # "Shhh…" (ISC-197)
      next unless user.web_push_enabled?
      next if user.in_quiet_hours?

      WebPushService.deliver(
        user: user,
        title: I18n.t("app.name"),
        body: "#{creator.display_name} · #{push_excerpt}",
        path: Rails.application.routes.url_helpers.messagerie_ping_path(ping_conversation)
      )
    end
  end

  # #1261 — les mêmes destinataires que le push (`notification_recipients` :
  # les participants humains, l'auteur exclu), sur le canal des compteurs.
  # L'auteur ne reçoit rien : son propre message ne lui est pas « non lu », ni
  # dans la mesure (`unread_message_counts_for`) ni ici.
  def diffuser_les_compteurs
    hub = ping_conversation.hub
    notification_recipients.each { |user| Notification.broadcast_count_to(user, hub) }
  end

  # Short, safe preview for the push payload: never leak an attachment's content,
  # never blow past a notification's usable length.
  def push_excerpt
    text = body.to_s.strip
    return I18n.t("pings.push.attachment_only", default: "vous a envoyé un fichier") if text.blank?

    text.truncate(120)
  end

  def notifier_le_boost(booster)
    return if creator.nil? || creator == booster || creator.ai?
    return if creator.mutes?(booster) || creator.notifications_silenced?
    return unless creator.allows_kind_in_scope?("boost") && creator.notifies_kind?("boost")
    return if Notification.where(recipient: creator, actor: booster, kind: "boost")
                          .where("created_at > ?", 3.hours.ago).exists?

    Notification.create!(recipient: creator, actor: booster, kind: "boost",
                         hub: ping_conversation.hub, recording: nil)
  end

  def summon_nova
    return if creator&.ai?
    return unless ping_conversation.participants.any?(&:ai?)
    return if ping_conversation.group? && !body.to_s.match?(/@nova\b/i)

    NovaPingReplyJob.perform_later(id)
  end
end
