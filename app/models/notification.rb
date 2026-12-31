class Notification < ApplicationRecord
  belongs_to :recipient, class_name: "User"
  belongs_to :actor, class_name: "User", optional: true
  belongs_to :recording, optional: true
  # 2026-12-23: a conversation of the Mail space, outside the spine (`MailNotice`).
  belongs_to :mail_conversation, optional: true
  # A new email that a colleague reads before it leaves: it has no conversation yet.
  belongs_to :mail_review, optional: true
  # #797 — le hub est une COLONNE et non plus une déduction par jointure. Une
  # notification hors spine (le boost d'un ping) n'a pas de recording : sans ce
  # rattachement direct, elle était invisible dans la sidebar, exclue par la
  # jointure elle-même. Rempli à la création depuis le recording quand il existe.
  belongs_to :hub, optional: true
  before_validation :deduire_le_hub, on: :create

  scope :unread, -> { where(read_at: nil) }
  scope :read, -> { where.not(read_at: nil) }
  scope :recent, -> { order(created_at: :desc) }
  # The subject of an email is only for those who still have the Mail lens there.
  # `mail: false`, for a token without that scope: no email at all. Whoever borrows
  # an account learns nothing of its personal mailbox.
  scope :with_mail_of, lambda { |user, mail: true|
    elsewhere = where(mail_conversation_id: nil, mail_review_id: nil)
    next elsewhere unless mail

    emails = where(hub_id: InterfaceGrant.for_interface("mail").where(user: user).select(:hub_id))
    if Current.impersonation
      private_ones = MailConversation.where(mailbox_id: Mailbox.personal.select(:id)).select(:id)
      emails = emails.where.not(mail_conversation_id: private_ones).or(emails.where(mail_conversation_id: nil))
    end
    elsewhere.or(emails)
  }

  # Michael, 2026-11-02 : « Dans le panneau des notifications, n'affiche plus
  # les notifications de messages dans la messagerie. La petite boule rouge sur
  # "Messagerie" est suffisante. » Les messages vivent dans la Messagerie (sa
  # boule rouge dans la My Bar) ; le panneau, la cloche et son point ne parlent
  # plus que du reste. Sont des messages de la Messagerie : tout ce qui naît
  # d'un salon (lignes, citations, réponses, boosts d'une ligne : leur recording
  # est un Campfire) et le boost d'un message direct (kind boost, sans
  # recording, voir `PingMessage#notifier_le_boost`).
  #
  # Les notifications NAISSENT toujours (push du navigateur, résumé du jour,
  # API) : seul l'affichage dans le panneau et son compteur les ignorent.
  scope :outside_messaging, lambda {
    channels = Recording.where(recordable_type: "Campfire").select(:id)
    where(recording_id: nil).where.not(kind: "boost")
      .or(where.not(recording_id: nil).where.not(recording_id: channels))
  }

  def messaging?
    recording_id.nil? ? kind == "boost" : recording&.recordable_type == "Campfire"
  end

  # La portée hub de la sidebar (ISC-195, aucune fuite inter-hubs). Depuis #797
  # elle se lit sur `hub_id` : plus de jointure, et surtout les notifications
  # hors spine (boost de ping) cessent d'être exclues par la jointure elle-même.
  #
  # Les notifications SANS HUB entrent partout. L'isolation de tout le reste ne
  # bouge pas : une notification de Catalunya porte le hub Catalunya et reste
  # invisible depuis la Wallonie.
  scope :in_hub, ->(hub) { where(hub_id: [ hub&.id, nil ]) }

  # What it speaks of.
  # Speaks of an email, for the Mail lens only.
  def email? = mail_conversation_id.present? || mail_review_id.present?
  def mailbox = (mail_conversation || mail_review)&.mailbox

  def title = recording&.title || (mail_conversation || mail_review)&.subject.presence || (I18n.t("notifications.mail.no_subject") if email?)

  def read? = read_at.present?
  def unread? = read_at.nil?

  def mark_read!
    update!(read_at: Time.current) unless read?
  end

  def mark_unread!
    update!(read_at: nil) if read?
  end

  # #804 — la sidebar Hey! et son badge se mettent à jour SEULS. Le flux est
  # nommé par (destinataire, hub) et signé par Turbo : personne ne peut s'y
  # abonner à la place d'un autre, et un hub ne déborde pas sur l'autre — la
  # sidebar est hub-scopée, son flux doit l'être aussi.
  #
  # Le rendu au chargement reste la vérité : sans JS (ou sans cable), la page
  # affiche exactement ce qu'elle affichait avant. Le temps réel n'ajoute rien
  # à l'état, il évite d'avoir à recharger pour le voir.
  after_create_commit :diffuser_arrivee
  after_update_commit :diffuser_lecture

  # Le badge après un `update_all` — qui ne déclenche aucun callback. « Tout
  # marquer lu » passe par là ; sans cet appel explicite, le compteur mentait
  # dans les autres onglets jusqu'au prochain chargement.
  # #1261 (ISC-1316) — LE MÊME CANAL, ÉTENDU. PAS UN SECOND.
  #
  # Ce flux `(destinataire, hub, :notifications)` portait le lanceur d'en-tête
  # depuis #804 ; il porte désormais AUSSI la boule rouge de la My Bar, et il
  # sert AUSSI les pings — qui ne créent pourtant aucune `Notification`
  # (ISC-66). Ouvrir un second canal pour eux aurait voulu dire deux
  # abonnements, deux signatures et deux vérités possibles à l'écran ; c'est
  # `PingMessage` et `PingConversation#mark_read_for` qui appellent ici.
  #
  # UN SEUL message pour les DEUX cibles (`broadcast_render_to` sur un gabarit
  # `.turbo_stream.erb`), et non deux `broadcast_replace_to`. Deux raisons, dont
  # une mesurée : le nombre de diffusions d'un geste est un oracle des bancs
  # (`notifications_realtime_test`, inchangé par cette issue) ; et deux messages
  # peuvent arriver séparés — le lanceur et la boule cligneraient l'un après
  # l'autre.
  #
  # `Turbo::StreamsChannel` et non les méthodes d'INSTANCE de
  # Turbo::Broadcastable : il n'y a ici aucun enregistrement à diffuser, juste
  # des compteurs recalculés.
  def self.broadcast_count_to(recipient, hub)
    return unless recipient && hub

    # #1263 (ISC-1329) — la diffusion porte AUSSI la section « À lire » de
    # l'accueil : ouvrir une conversation la marque lue, et la ligne doit
    # disparaître de la file sans qu'on recharge. `ReadingQueue` tient les deux
    # agrégats dont `UnreadTally` prend la somme — un seul chemin de mesure, ici
    # comme en requête. Une cible absente du document (toutes les pages sauf
    # l'accueil) est un non-événement pour Turbo.
    file = ReadingQueue.for(recipient, hub)
    Turbo::StreamsChannel.broadcast_render_to recipient, hub, :notifications,
                                              partial: "shared/unread_broadcast",
                                              locals: file.tally.to_locals.merge(a_lire: file, viewer: recipient)
  ensure
    # v2 : la colonne de la Messagerie relit ses non-lus (signal JSON, après la v1).
    Messagerie::Diffusion.colonne!(recipient, hub)
  end

  # Michael, 2026-11-16 : les notifications sont PAR HUB. Le compteur suit le
  # hub où l'on se trouve ; sans hub (hors requête), il compte tout, comme avant.
  def self.unread_count_for(recipient, hub = nil)
    scope = where(recipient: recipient, read_at: nil).outside_messaging.with_mail_of(recipient)
    scope = scope.in_hub(hub) if hub
    scope.count
  end

  # ── Regroupement par projet (Michael, 2026-11-16) ─────────────────────────
  # « Nouveautés pour toi » se lit PAR PROJET : le nom du projet est l'en-tête
  # d'un groupe, et chaque groupe a son « Tout marquer lu ». La clé d'un groupe
  # est l'id du projet (le bucket du recording), « none » pour ce qui n'en a
  # pas (le boost d'un ping, l'export du hub).
  NO_PROJECT = "none".freeze

  def group_key = (recording&.bucket_id || NO_PROJECT).to_s

  def self.group_dom_id(key) = "notif_group_#{key}"

  # Les notifications d'un groupe, une portée prête à filtrer.
  def self.in_group(key)
    if key.to_s == NO_PROJECT
      where(recording_id: nil)
    else
      where(recording_id: Recording.where(bucket_id: key).select(:id))
    end
  end

  # Le contenu FRAIS d'un groupe « Nouveautés pour toi » : ce que la diffusion
  # et les réponses re-rendent quand une ligne arrive ou s'en va.
  def self.new_for_you_group(recipient, hub, key)
    where(recipient: recipient).in_hub(hub).unread.outside_messaging.with_mail_of(recipient).in_group(key)
      .includes(:actor, recording: :bucket).recent.limit(100).to_a
  end

  # « Tout marquer lu » passe par `update_all` : aucun callback, donc aucun des
  # `remove` par ligne. Sans ce rendu, les autres onglets gardaient trois lignes
  # « non lues » sous un badge éteint — deux vérités contradictoires à l'écran.
  # Une seule diffusion plutôt que N suppressions : la liste vide EST le message.
  def self.broadcast_new_for_you_cleared_to(recipient, hub)
    return unless recipient && hub
    Turbo::StreamsChannel.broadcast_replace_to recipient, hub, :notifications,
                                               target: "notif_new_for_you_list",
                                               partial: "shared/notif_new_for_you_list",
                                               locals: { notifications: [], hub: hub }
  end

  # « Tout marquer lu » d'UN projet (2026-11-16) : son groupe quitte les
  # autres onglets, en une seule diffusion.
  def self.broadcast_group_cleared_to(recipient, hub, key)
    return unless recipient && hub
    Turbo::StreamsChannel.broadcast_remove_to recipient, hub, :notifications, target: group_dom_id(key)
  end

  # #794 — rattraper les onglets restés ouverts à la levée du silence : pendant
  # « Chut… » aucune arrivée n'a été diffusée, donc leur liste « Nouveau pour toi »
  # est en retard. L'onglet où l'on a levé le silence, lui, se re-rend tout seul
  # par la redirection — c'est pour les AUTRES que ceci existe.
  def self.broadcast_new_for_you_to(recipient, hub)
    return unless recipient && hub

    notifications = where(recipient: recipient).in_hub(hub).unread.outside_messaging.with_mail_of(recipient)
                      .includes(:actor, recording: :bucket).recent.limit(100)
    Turbo::StreamsChannel.broadcast_replace_to recipient, hub, :notifications,
                                               target: "notif_new_for_you_list",
                                               partial: "shared/notif_new_for_you_list",
                                               locals: { notifications: notifications, hub: hub }
  end

  private

  def deduire_le_hub
    self.hub_id ||= recording&.bucket&.hub_id
  end

  # Les flux Turbo à viser. Une notification sans hub ne diffuse RIEN : elle
  # n'a pas de flux à viser, et en inventer un l'enverrait dans des onglets qui
  # ne l'attendent pas.
  def hubs_de_diffusion
    hub ? [ hub ] : []
  end

  def diffuser_arrivee
    return if hubs_de_diffusion.empty?
    # #794 — pendant « Chut… », la notification EXISTE mais ne s'annonce PAS :
    # ni ligne qui surgit dans la sidebar, ni badge qui bondit. C'est là toute la
    # différence entre « différer » et « supprimer », et entre Shhh et les heures
    # calmes : les heures calmes ne coupent que le push du navigateur, Shhh coupe
    # aussi la mise en avant dans l'application. Rien n'est perdu — la sidebar
    # rendue par le serveur les montre dès qu'on l'ouvre, et la levée du silence
    # rattrape les autres onglets (`NotificationsSilencesController#destroy`).
    return if recipient&.notifications_silenced?
    # 2026-11-02 : un message de la Messagerie n'entre pas dans le panneau ;
    # sa boule rouge, elle, se met à jour par son propre chemin.
    return if messaging?

    # 2026-11-16 — la ligne arrive DANS SON GROUPE : le groupe entier est
    # re-rendu et posé en tête (Turbo retire l'ancien exemplaire du même `id`).
    hubs_de_diffusion.each do |target|
      Turbo::StreamsChannel.broadcast_render_to recipient, target, :notifications,
                                                partial: "shared/notif_group_broadcast",
                                                locals: { recipient: recipient, hub: target, key: group_key }
    end
    diffuser_compteur
  end

  # Lue ailleurs : la ligne quitte « Nouveau pour toi » dans les autres onglets.
  # La laisser en non-lue après lecture est pire qu'un léger retard — c'est une
  # notification qui redemande une attention déjà donnée.
  def diffuser_lecture
    targets = hubs_de_diffusion
    return if targets.empty?

    # ISC-1350 (#1274) — la ligne DÉMÉNAGE au lieu de s'évaporer, et dans les
    # deux sens : « Nouveau pour toi » → « Précédentes » quand on la lit,
    # l'inverse quand on la remet en non-lue. Un `remove` seul faisait disparaître
    # la ligne des autres onglets sans jamais la montrer arriver ailleurs — le
    # même geste, fait ici, la déplaçait. Un seul message porte les deux actions
    # (cf. `shared/_lecture_broadcast`).
    if saved_change_to_read_at? && !messaging?
      targets.each do |target|
        Turbo::StreamsChannel.broadcast_render_to recipient, target, :notifications,
                                                  partial: "shared/lecture_broadcast",
                                                  locals: { n: self, unread: unread?, hub: target }
      end
    end
    diffuser_compteur
  end

  # #1261 — le compteur ne se rend plus ici : il vit dans `broadcast_count_to`,
  # qui est aussi la porte des pings. Deux écritures du même rendu auraient
  # divergé au premier changement de surface.
  def diffuser_compteur
    hubs_de_diffusion.each { |target| self.class.broadcast_count_to(recipient, target) }
  end
end
