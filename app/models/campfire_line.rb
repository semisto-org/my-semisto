class CampfireLine < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded
  include PiecesRichesSures # relecture de #24 : les pièces d'un corps riche triées à l'écriture

  # Michael, 2026-10-07 — le salon d'un projet ARCHIVÉ se lit, on n'y écrit
  # plus (ni ligne nouvelle, ni retouche) tant que le projet n'est pas
  # désarchivé. Même refus que la garde ci-dessus, et même borne : sans acteur
  # (import, job d'aperçu de lien), rien n'est gardé. Supprimer reste permis —
  # retirer une donnée sensible n'est pas écrire.
  before_save :refuser_si_salon_archive

  # #801 — la recherche globale atteint le chat. Le vocabulaire de recherche est
  # celui de toute l'app (insensible à la casse ET aux accents) : personne ne tape
  # « Grèce » dans un champ de recherche.
  include AccentInsensitive

  include HasVoiceNote # voice note (#32)

  belongs_to :campfire
  # A line is authored by a User (human or Nova) OR a Chatbot (issue #49) —
  # exactly one of the two. `creator` keeps its name for the human/Nova author
  # (backward compatible); `chatbot` is the external-integration author.
  belongs_to :creator, class_name: "User", optional: true
  belongs_to :chatbot, optional: true
  # #796 — répondre à une ligne précise, comme dans un ping (`PingMessage#reply_to`).
  # `nullify` en base : supprimer une ligne ne doit pas emporter les réponses
  # qu'elle a suscitées, qui appartiennent à d'autres.
  belongs_to :reply_to, class_name: "CampfireLine", optional: true
  has_many :replies, class_name: "CampfireLine", foreign_key: :reply_to_id, dependent: :nullify, inverse_of: :reply_to
  # 🚀 Boosts (ISC-183) — chat lines are boostable like ping messages, via the
  # same polymorphic annexe. Off-spine table; the boost is inherited all the same.
  has_many :boosts, as: :boostable, dependent: :destroy
  # @mention Campfire (it. 5 loop) — le MÊME scan que les pings (MentionScan),
  # borné aux membres du PROJET du salon. Être cité prévient IMMÉDIATEMENT
  # (kind « mention »), là où l'ambiant reste le « chat » coalescé (ISC-467).
  has_many :mentions, as: :mentionable, dependent: :destroy
  # 2026-11-04 — « Garder de côté » : la marque personnelle part avec la ligne.
  has_many :saved_messages, as: :message, dependent: :delete_all
  include MentionScan
  include ApercuDeLien # #1445 — l'aperçu riche du premier lien
  include FilDeDiscussion # #1444 — les fils de discussion

  # Ce que le fil d'un salon précharge pour rendre ses lignes : la citation, et
  # pour les fils (#1444) la racine d'une réponse et les répondants d'une racine.
  # `mentions` : une @mention ouvre la fiche de la personne (2026-10-06).
  # Le corps riche, la note vocale, le fichier joint et les réactions : chacun
  # coûtait UNE requête PAR LIGNE (mesuré le 2026-10-28 : 500 requêtes sur les
  # 520 de l'ouverture d'un canal de 100 lignes).
  AVEC_LE_FIL = [ :creator, :rich_text_rich_body,
                  { mentions: :mentioned_user, reply_to: :creator, thread_parent: :creator, thread_replies: :creator,
                    voice_note_attachment: :blob, attachment_attachment: :blob, boosts: :booster } ].freeze

  # Un fichier posté dans le chat — leur composer porte un trombone à côté de
  # l'emoji et du micro. « Voilà la parcelle » avec la photo vaut mieux que la
  # même phrase suivie d'un aller-retour vers Docs & Fichiers.
  has_one_attached :attachment

  # #597 — le corps RICHE, posé À CÔTÉ du corps texte, jamais à sa place.
  #
  # `campfire_lines.body` est une colonne texte simple, et elle le reste : aucune
  # migration ne la touche, aucune ligne déjà écrite ne bouge. ActionText range
  # le riche dans sa table polymorphe `action_text_rich_texts`. Une ligne
  # ancienne n'a donc pas de `rich_body` et se rend comme avant, par `chat_body`.
  #
  # `store_if_blank: false` : sans ça, un éditeur laissé vide (Lexxy rend
  # `<p><br></p>`, qui n'est pas une chaîne blanche) écrirait une ligne riche
  # vide en base à chaque envoi de note vocale ou de fichier.
  has_rich_text :rich_body, store_if_blank: false

  # Le corps riche, MIROITÉ en texte dans `body`. C'est ce qui garde tous les
  # lecteurs de `body` en état de marche sans les toucher un par un : Nova
  # (`@nova` en expression régulière ci-dessous), `NovaReplyJob` qui compose son
  # contexte à partir des douze dernières lignes, la recherche, l'API. Le RENDU,
  # lui, préfère toujours `rich_body` — le miroir est une lecture de secours,
  # pas la source.
  before_validation :normalize_rich_body
  before_validation :mirror_rich_body_into_body

  # A line carries text OR a rich body (#597) OR a voice note (#32) OR a file —
  # at least one is required.
  validate :some_content_present

  # `rich_body?` vient de `has_rich_text` et suffit : mesuré, il rend FAUX sur
  # `<p><br></p>`, `<p>&nbsp;</p>` et `<div><br></div>` — les formes d'un éditeur
  # vide — parce qu'ActionText délègue sa présence au texte, pas au balisage.
  # J'avais d'abord doublé ce prédicat d'un `to_plain_text.strip.present?` ; en
  # cassant la règle pour vérifier qu'un test rougissait, AUCUN n'a bougé : la
  # clause ne défendait rien. Le comportement, lui, reste épinglé par
  # `campfire_line_rich_body_test` (« un corps riche vide ne compte pas comme du
  # contenu »), quelle que soit la mécanique qui le produit.

  # Une image se montre dans le fil ; le reste se télécharge.
  def attachment_image? = attachment.attached? && attachment.content_type.to_s.start_with?("image/")
  validate :exactly_one_author
  # Une citation ne sort pas de son salon : citer une ligne d'un autre salon
  # ferait lire son texte à qui n'y a pas accès. Vérifié quand la citation
  # change seulement, pour ne pas bloquer une retouche d'une ligne ancienne.
  validate :citation_dans_le_salon, if: -> { reply_to_id.present? && will_save_change_to_reply_to_id? }

  # Real-time via Solid Cable + Turbo Streams — PREPEND, pas append.
  #
  # La liste est en `flex-direction: column-reverse` (le mécanisme d'ancrage
  # relevé chez Basecamp : la conversation colle au bas sans une ligne de JS).
  # Dans cette direction, le PREMIER enfant du DOM se rend EN BAS — un `append`
  # ferait donc apparaître les nouveaux messages EN HAUT, à rebours du fil.
  after_create_commit :diffuser_creation

  # #797 — le salon est « streamy » : une correction ou une suppression
  # disparaît pour tout le monde sans rechargement, un boost apparaît en direct.
  # Les pings avaient les trois diffusions depuis toujours ; le chat n'avait que
  # la création.
  after_update_commit :diffuser_remplacement
  after_destroy_commit :diffuser_retrait

  # Summon Nova when @mentioned (and don't let Nova reply to herself).
  after_create_commit :summon_nova

  # « Me prévenir quand on discute » (parité Basecamp) — les abonnés du SALON
  # sont prévenus qu'il s'y passe quelque chose. L'abonnement EST l'opt-in : qui
  # ne suit pas le salon ne reçoit rien, exactement comme chez eux.
  after_create_commit :fan_out_notifications
  # Une ligne qui ne porte que l'un des fichiers suivants d'un envoi (API v2).
  attr_accessor :suite_d_envoi
  after_update_commit :sync_mentions

  # #1262 (ISC-1324) — LE COMPTEUR DES MEMBRES DU PROJET, EN DIRECT.
  #
  # Distinct de `fan_out_notifications`, qui décide QUI EST PRÉVENU (les abonnés,
  # les cités, le réveil de #795) : ici on ne prévient personne de plus, on
  # rafraîchit un NOMBRE déjà vrai côté serveur. C'est précisément le trou que
  # l'issue nomme — un membre du projet non abonné n'avait rien, pas même un
  # compteur qui bouge.
  #
  # Le flux est celui de #804, étendu par #1261 : `(destinataire, hub,
  # :notifications)`, une diffusion par personne parce que le nombre dépend de la
  # personne. Pas de coalescence — c'est un `replace`, le dernier gagne — et le
  # coût est borné par la taille du projet.
  after_create_commit :diffuser_compteurs_du_projet

  # The author of the line, whichever kind. Both User and Chatbot respond to
  # #display_name and #id, so the shared avatar partial renders either with no
  # type check.
  def author = creator || chatbot

  # #797 — booster une ligne PRÉVIENT son auteur, coalescé 3 h comme la spine
  # (`Recording#boost!`). Jusqu'ici un boost de chat ne notifiait personne : on
  # réagissait à un message que son auteur ne voyait jamais.
  def boost!(booster:, content:)
    boost = boosts.create!(booster: booster, content: content)
    notifier_le_boost(booster)
    diffuser_remplacement # le boost apparaît en direct chez les autres
    boost
  end

  # Le déboost aussi se voit : sans ça la pastille restait à l'écran des autres
  # jusqu'au prochain rechargement, et une réaction retirée continuait d'exister
  # pour tout le monde sauf pour celui qui l'a retirée.
  def remove_boost!(boost)
    boost.destroy!
    diffuser_remplacement
    boost
  end

  # Qui a le droit de quoi sur une ligne — la règle vit ICI, lue par le
  # contrôleur ET par le menu ··· de la vue.
  #
  # #576 : depuis que le ··· se pose sur TOUTES les lignes (mesuré chez Basecamp
  # le 2026-08-03 : leurs 17 lignes le portent, quatre auteurs, aucune au
  # lecteur), son contenu varie. Un menu à contenu variable ne vaut que si ce
  # contenu suit EXACTEMENT ce que le serveur accorde : sinon il affiche des
  # gestes qui finiront en 403. Une seule règle, deux lecteurs — aucun item ne
  # peut s'afficher sans son droit, par construction.
  #
  # Parité Basecamp art. 1052 : on MODIFIE sa ligne, et seulement la sienne. Un
  # admin de hub n'a pas ce droit, et le ··· ne le lui propose pas — #799 ne le
  # lui donne pas non plus. Réécrire les mots de quelqu'un d'autre SOUS SA
  # SIGNATURE n'est pas de la modération : c'est faire dire à un membre ce qu'il
  # n'a pas dit, et rien à l'écran ne le révélerait.
  def editable_by?(user) = user.present? && creator_id.present? && creator_id == user.id

  # #799 — SUPPRIMER, en revanche, s'ouvre aux admins du hub (parité Basecamp :
  # « admins and owners can delete other people's chat messages »). Le besoin
  # n'est pas théorique — un message parti avec une donnée sensible, un chatbot
  # en boucle : sans ce droit, personne ne peut retirer la ligne et le seul
  # recours est la base de données.
  #
  # C'est la note qui précédait cette méthode qui devient vraie : « supprimer et
  # corriger ne resteront pas forcément le même droit ». Les voilà séparés.
  def destroyable_by?(user)
    return false if user.blank?
    return true if editable_by?(user)

    hub_id = campfire.recording&.bucket&.hub_id
    hub_id.present? && Membership.exists?(user_id: user.id, hub_id: hub_id, role: "admin")
  end

  # #801 — les lignes de chat que JE peux lire : celles des salons visibles dans
  # CE hub. La règle de visibilité n'est pas réécrite ici — c'est
  # `Recording.visible_to`, celle de tous les écrans, appliquée au salon porteur.
  # Une règle recopiée est une fuite qui attend son tour.
  #
  # C'est aussi ce qui BORNE la requête : mes lignes sont bornées par mes projets,
  # jamais par le hub entier. Le filtre tombe sur `campfire_id`, indexé, AVANT que
  # le moindre `ILIKE` ne s'exécute.
  scope :visible_to, ->(user, hub) {
    salons = Recording.visible_to(user, hub).where(recordable_type: "Campfire").active.select(:recordable_id)
    where(campfire_id: salons)
  }

  # Le corps est TOUJOURS du texte plat interrogeable : `mirror_rich_body_into_body`
  # recopie le texte d'une ligne riche dans `body` à chaque sauvegarde. Une seule
  # colonne à interroger, donc, et pas de jointure vers ActionText.
  scope :search, ->(query) {
    q = query.to_s.strip
    next none if q.blank?

    where(*ilike_unaccent([ "campfire_lines.body" ], q))
  }

  # #1445 — l'aperçu du lien est prêt : la ligne se rend à nouveau partout.
  def diffuser_apercu = diffuser_remplacement

  # #1444 — le conteneur que racine et réponses d'un fil partagent, et la
  # rediffusion de la racine quand son compteur de réponses bouge.
  def conteneur_du_fil = campfire_id

  def diffuser_racine = diffuser_remplacement

  # « @canal » (Michael, 2026-10-26, façon Slack @channel) — prévient TOUS les
  # membres du canal, d'une voix de mention. « @channel » est accepté aussi :
  # c'est le réflexe de qui sort de Slack. Le texte n'est cité que s'il est un
  # mot à lui seul — « @canalisation » ne prévient personne.
  CANAL = /(?<![\w@])@(canal|channel)(?![\w'-])/i

  def mentionne_le_canal?
    return false if chatbot.present?

    mention_scan_text.match?(CANAL)
  end

  # Qui un « @canal » prévient : les membres du projet du salon — ou, pour une
  # réponse restée dans son fil, ceux qui suivent ce fil (Slack fait de même).
  # Comme chez Slack, un canal EN SOURDINE ne se fait pas réveiller par
  # « @canal » : seule une citation nominative passe la sourdine.
  def destinataires_du_canal
    @destinataires_du_canal ||= begin
      if mentionne_le_canal?
        audience = reponse_de_fil? && !also_in_channel? ? participants_du_fil : mentionable_users.to_a
        audience = audience.compact.uniq.reject { |u| u.ai? || u.id == creator_id }
        sourdine = ChannelMute.user_ids_muting(campfire, audience)
        audience.reject { |u| sourdine.include?(u.id) }
      else
        []
      end
    end
  end

  private

  # La pièce fermée du scan : les membres du PROJET du salon.
  def mentionable_users
    campfire.recording&.bucket&.members || User.none
  end

  # #798 — le hub du salon, pour résoudre les GROUPES cités. Le salon vit dans un
  # projet, le projet dans un hub : jamais d'autre.
  def mention_scan_hub
    campfire.recording&.bucket&.hub
  end

  # Une ligne riche se scanne sur son texte PLAT.
  def mention_scan_text
    rich_body? ? rich_body.to_plain_text : body.to_s
  end

  # Une ligne dit quelque chose : du texte, du texte riche, une note vocale ou
  # un fichier. Les quatre voies sont écrites ici plutôt que dans un `unless:`
  # qui grossissait à chaque nouvelle voie.
  def some_content_present
    return if body.present? || rich_body? || voice_note.attached? || attachment.attached?

    errors.add(:body, :blank)
  end

  # Un éditeur riche laissé vide n'est pas vide au sens d'ActiveRecord : Lexxy
  # rend `<p><br></p>`, Trix `<div></div>`. ActionText le sait — `rich_body?`
  # rend bien FAUX dessus — mais il a QUAND MÊME construit l'enregistrement, et
  # l'autosave l'insère. Une photo ou une note vocale, qui partent avec le
  # formulaire et donc avec un éditeur vide, écriraient chacune une ligne
  # d'ActionText vide. Mesuré : 1 de trop par envoi.
  #
  # Le setter public (`self.rich_body = nil`) ne suffit PAS : celui que
  # `store_if_blank: false` génère ne détruit que si `rich_body?` est vrai, et il
  # est justement faux ici. Écrit après l'avoir constaté — la première version de
  # cette méthode l'appelait et ne faisait rien du tout.
  #
  # `association(...).target` plutôt que le lecteur : `ActionText::RichText`
  # délègue `nil?` à son corps, donc « y a-t-il un enregistrement ? » ne se
  # demande pas avec `nil?` ni avec `blank?`, qui parlent tous deux du CONTENU.
  def normalize_rich_body
    riche = association(:rich_text_rich_body).target
    return unless riche.is_a?(ActionText::RichText)
    return if rich_body?

    riche.mark_for_destruction
  end

  # Le miroir. Il n'écrit QUE quand le riche porte quelque chose : sans ce
  # garde, la moindre mise à jour d'une ligne ancienne (un boost, une pièce
  # jointe) écraserait son `body` par la chaîne vide d'un riche inexistant.
  def mirror_rich_body_into_body
    self.body = rich_text_rich_body.to_plain_text.strip if rich_body?
  end

  # Exactly one author: a User or a Chatbot, never both, never none.
  def citation_dans_le_salon
    errors.add(:reply_to, :invalid) unless reply_to && reply_to.campfire_id == campfire_id
  end

  def exactly_one_author
    return if creator.present? ^ chatbot.present?

    errors.add(:base, "une ligne doit avoir exactement un auteur (utilisateur ou chatbot)")
  end

  # Un salon vivant produit vingt lignes en cinq minutes. Sans regroupement, ce
  # serait vingt notifications pour une seule conversation — la fonction se
  # désactiverait d'elle-même au bout d'une journée. `notify!` sait déjà grouper
  # (`coalesce:`), comme les boosts et les rappels : on s'en sert.
  CHAT_COALESCE = 30.minutes

# L'ordre est la moitié du contrat : les mentions se SYNCHRONISENT d'abord
# (le scan écrit les lignes), les dirigées partent ensuite, et l'ambiant
# EXCLUT les cités — une seule voix par personne, la plus interruptive.
def fan_out_notifications
  # Les fichiers de plus d'un même envoi (un par ligne, comme en v1) suivent
  # la première ligne, qui a déjà prévenu : ils ne notifient pas une 2e fois.
  return campfire.update_column(:last_activity_at, created_at) if suite_d_envoi

  sync_mentions unless chatbot.present?
  # #795 — l'état d'endormissement se lit AVANT de le remettre à zéro : c'est
  # l'écart avec la ligne précédente qui dit si la salle se réveille.
  reveil = salon_endormi? && salon_reveille_le_projet?
  notify_mentioned
  notify_replied_to
  notify_room_subscribers(reveil: reveil)
  campfire.update_column(:last_activity_at, created_at)
end

# #795 — « la salle se réveille » (parité Basecamp) : au-delà de ce silence, un
# message pousse TOUT le projet et non les seuls abonnés. Un salon qui n'a
# jamais parlé compte comme endormi — sa première ligne est justement celle
# qu'il ne faut pas rater.
WAKE_AFTER = 6.hours

def salon_endormi?
  derniere = campfire.last_activity_at
  derniere.nil? || derniere < WAKE_AFTER.ago
end

# #825 — un salon qui n'abonne pas d'office ne RÉVEILLE pas non plus le projet.
# Le réveil pousse un message à TOUS les membres, abonnés ou non : le laisser
# actif sur un second Chat rendrait son réglage décoratif — on n'y serait pas
# abonné, mais on y serait quand même interrompu six heures plus tard. Seuls la
# cloche et les @mentions parlent depuis une instance à abonnement coupé.
def salon_reveille_le_projet?
  outil = campfire.recording&.tool_instance
  outil.nil? || outil.auto_subscribe?
end

# #796 — répondre à quelqu'un le prévient, abonné au salon ou pas : une réponse
# est adressée, comme une citation. Le kind reste « chat » (c'est bien du salon
# qu'on parle) mais SANS coalescence — une réponse qui n'arrive pas parce qu'une
# autre est passée dans les trois dernières heures, c'est une question restée
# sans réponse pour une raison invisible.
#
# Rien n'est envoyé si l'auteur d'origine est déjà cité dans la ligne : le
# pipeline garde une seule voix par personne, la plus interruptive.
def notify_replied_to
  return if chatbot.present?

  cible = reply_to&.creator
  return if cible.nil? || cible.ai? || cible == creator
  return if mentions.map(&:mentioned_user).include?(cible) || destinataires_du_canal.include?(cible)

  recording = campfire.recording
  return unless recording

  recording.notify!(kind: "chat", actor: creator, recipients: [ cible ])
end

# Être cité prévient tout de suite, abonné au salon ou pas — c'est le sens
# d'une citation. Le pipeline calme (mute, Shhh, portée, heures) vit dans
# notify! ; une IA citée n'est pas notifiée (Nova a son summon).
def notify_mentioned
  return if chatbot.present?

  recording = campfire.recording
  return unless recording

  cibles = mentions.includes(:mentioned_user).map(&:mentioned_user).reject { |u| u.nil? || u.ai? || u == creator }
  cibles = (cibles + destinataires_du_canal).uniq
  return if cibles.empty?

  recording.notify!(kind: "mention", actor: creator, recipients: cibles)
end

def notify_room_subscribers(reveil: false)
    # Une ligne de chatbot n'a pas d'auteur User, et toute la chaîne de
    # notification (sourdine, poussée, « qui a agi ») est clée sur un User. Les
    # chatbots ne notifient donc pas encore — c'est écrit, pas oublié.
    #
    # #795, décision : une ligne de chatbot ne RÉVEILLE pas non plus la salle.
    # Un réveil est une interruption large, et une intégration qui publie à 3 h
    # du matin réveillerait tout le projet sans que personne n'ait parlé.
    return if chatbot.present?

    recording = campfire.recording
    return unless recording

    # #795 — au réveil, les membres du projet S'AJOUTENT aux abonnés ; ils ne les
    # remplacent pas. Écrit d'abord comme un remplacement, et deux tests
    # existants l'ont attrapé : un abonné qui n'est pas (ou plus) membre du
    # projet perdait sa notification précisément le jour où le salon se
    # rallumait. On ne retire jamais quelqu'un qui a demandé à être prévenu.
    #
    # Hors réveil, seuls les abonnés, coalescés — un bavardage continu ne doit
    # pas devenir une pluie de notifications.
    abonnes = recording.subscriptions.includes(:user).map(&:user).compact
    audience = reveil ? abonnes + recording.bucket.members.to_a : abonnes
    # #1444 — une réponse de fil prévient ceux qui suivent le fil ; restée dans
    # le fil (« Envoyer aussi dans le canal » décoché), elle ne prévient qu'eux.
    if reponse_de_fil?
      audience = also_in_channel? ? audience + participants_du_fil : participants_du_fil
    end

    # Les cités ET la personne à qui l'on répond sont déjà prévenus, chacun par
    # une voix plus directe : l'ambiant les retire (une seule voix par personne).
    # Nova est membre de TOUT projet (`ensure_nova_membership`) : sans ce filtre,
    # le réveil lui écrivait à chaque fois. Une IA n'a pas de barre de
    # notifications à consulter — elle a son summon (@nova). Le canal citation
    # l'écartait déjà ; l'ambiant le fait maintenant aussi.
    destinataires = audience.compact.uniq.reject(&:ai?) -
                    [ creator ] - mentions.map(&:mentioned_user) - [ reply_to&.creator ].compact -
                    destinataires_du_canal
    # #1447 — un salon en sourdine ne notifie plus son bavardage. Les voix
    # directes (mention, réponse à soi) passent par leurs propres chemins,
    # plus haut, et restent entendues.
    sourdine = ChannelMute.user_ids_muting(campfire, destinataires)
    destinataires = destinataires.reject { |u| sourdine.include?(u.id) }
    return if destinataires.empty?

    recording.notify!(kind: "chat", actor: creator, recipients: destinataires, coalesce: CHAT_COALESCE)
  end

  # Le partial de la ligne est rendu PAR UTILISATEUR (`Current.user` décide du
  # menu ··· et du ✕ d'une pastille). Une diffusion sert un seul HTML à tout le
  # monde : hors requête, `Current.user` est nul, donc les items « à soi »
  # (modifier, supprimer, retirer sa réaction) n'y figurent pas. Ils reviennent
  # au premier rendu de page. L'écart est assumé : servir un HTML par abonné
  # coûterait une diffusion par personne pour un menu qui se rouvre de toute
  # façon. `campfire:` est passé explicitement — le partial en a besoin pour les
  # chemins de boost, et sans lui la rangée de réactions ne se rend pas du tout.
  def diffuser_remplacement
    broadcast_replace_to campfire, target: dom_id, partial: "campfire_lines/line",
                         locals: { line: self, campfire: campfire.recording }
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :modifie)
  end

  def dom_id = ActionView::RecordIdentifier.dom_id(self)

  def notifier_le_boost(booster)
    return if creator.nil? || creator == booster || creator.ai?

    recording = campfire.recording
    return unless recording

    recording.notify!(kind: "boost", actor: booster, recipients: [ creator ], coalesce: 3.hours)
  end

  # #1444 — une réponse de fil arrive dans le panneau du fil ; dans le flux
  # principal seulement si elle y est envoyée aussi.
  def diffuser_creation
    if dans_le_flux?
      broadcast_prepend_to campfire, target: "campfire_lines", partial: "campfire_lines/line",
                           locals: { line: self, campfire: campfire.recording }
    end
    return unless reponse_de_fil?

    broadcast_append_to [ thread_parent, :fil ], target: "fil_reponses_#{thread_parent_id}", partial: "campfire_lines/line",
                        locals: { line: self, campfire: campfire.recording, en_fil: true }
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :cree)
  end

  def diffuser_retrait
    broadcast_remove_to campfire, target: dom_id
    return unless reponse_de_fil?

    broadcast_remove_to [ thread_parent, :fil ], target: "fil_#{dom_id}"
    thread_parent.reload.diffuser_racine
  rescue ActiveRecord::RecordNotFound
    nil
  ensure
    # v2 : le signal JSON, APRÈS la v1 (`Messagerie::Diffusion` journalise ses pannes).
    Messagerie::Diffusion.message!(self, :retire)
  end

  # #1262 (ISC-1324) — voir la note du callback. L'AUTEUR est exclu : sa propre
  # ligne ne lui est pas non lue, et lui rediffuser un compteur inchangé ferait
  # clignoter sa pastille pour rien. Nova aussi — une IA n'a pas d'en-tête.
  def diffuser_compteurs_du_projet
    recording = campfire.recording
    projet = recording&.bucket
    hub = projet&.hub
    return if hub.nil?

    projet.members.each do |membre|
      next if membre.nil? || membre.id == creator_id || membre.ai?

      Notification.broadcast_count_to(membre, hub)
    end
  end

  def summon_nova
    # Chatbot lines have no User creator and must never wake Nova; Nova never
    # replies to herself either.
    return if chatbot.present? || creator&.ai?

    NovaReplyJob.perform_later(id) if body.to_s.match?(/@nova\b/i)
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = campfire&.bucket

  def refuser_si_salon_archive
    return if Current.user.nil?

    projet = projet_garde_ecriture
    raise Project::ReadOnlyAccess, projet if projet&.archived?
  end
end
