class User < ApplicationRecord
  include User::Birthday # 2026-10-28 — jour et mois, fêtés sur le calendrier du hub
  # ── #1063 (ISC-965) — `users.name` EST MORTE, MAIS ELLE EST ENCORE LÀ ───────
  #
  # Posé en TOUT PREMIER, avant la moindre association, validation ou méthode :
  # `ignored_columns` gouverne la table d'attributs que Rails construit pour ce
  # modèle, et il vaut mieux qu'aucune ligne de cette classe n'ait pu toucher
  # `name` avant. Plus personne ne peut donc écrire `user.name` — ça lève
  # `NoMethodError`, ce qui est exactement le comportement voulu : on veut que le
  # code qui lisait l'ancien champ s'ARRÊTE, pas qu'il lise une valeur figée au
  # jour de la migration.
  #
  # La colonne n'est pas supprimée : sa donnée d'origine reste en base, intacte,
  # et le retour arrière tient dans le retrait de cette ligne. Sa suppression
  # sera un geste ultérieur, après relecture des vrais comptes par Michael.
  self.ignored_columns += %w[name]

  # #549 — levée quand une fusion de comptes (Merge people) est refusée.
  class MergeError < StandardError; end

  has_many :up_next_items, dependent: :destroy
  scope_regime :global # ISC-204 — login global multi-hub (aucun hub_id)
  has_secure_password

  # #1187 — LE LIEN QU'ON REÇOIT PARCE QU'UN AUTRE A AGI VIT 10 JOURS.
  #
  # Le jeton de reset de Rails (`password_reset_token`, 15 minutes) suppose un
  # scénario précis : la personne vient de cliquer « mot de passe oublié », elle
  # est devant son écran, le mail arrive, elle l'ouvre. L'invitation, elle, part
  # quand quelqu'un D'AUTRE agit — un admin ajoute des stagiaires au hub, un hub
  # naît avec son premier admin, un coordinateur dépanne un membre. Le
  # destinataire est ailleurs, parfois pour plusieurs jours ; un quart d'heure lui
  # livre un lien déjà mort, et l'arrivée dans l'équipe devient un ticket de
  # support.
  #
  # Même mécanique que le reset — jeton signé, aucune colonne, invalidé dès que
  # le mot de passe change parce que le sel du digest est dans la charge utile —
  # seule la durée diffère. Le reset self-service garde ses 15 minutes : là, la
  # personne EST devant son écran, et une fenêtre courte est un gain net.
  INVITATION_TOKEN_EXPIRES_IN = 10.days

  # …ET IL RESTE LISIBLE APRÈS SA MORT (#1187 b).
  #
  # C'est la raison pour laquelle ce jeton n'est PAS un `generates_token_for` :
  # un jeton Rails périmé ne se relit pas, il ne dit même plus DE QUI il parlait.
  # L'écran ne pouvait alors que renvoyer vers « mot de passe oublié » — soit
  # demander à quelqu'un qui n'a jamais eu de mot de passe d'en réclamer un
  # nouveau, en retapant son adresse. On sépare donc deux durées : la SIGNATURE
  # vit un an (assez pour reconnaître la personne et lui reposter un lien d'un
  # clic), la VALIDITÉ vit 10 jours et se vérifie ici, sur l'horodatage porté
  # par la charge utile.
  INVITATION_TOKEN_READABLE_FOR = 1.year

  def invitation_token
    self.class.invitation_message_verifier.generate(
      { "id" => id, "salt" => password_salt&.last(10), "at" => Time.current.to_i },
      purpose: :invitation, expires_in: INVITATION_TOKEN_READABLE_FOR)
  end

  def self.invitation_message_verifier = Rails.application.message_verifier("user/invitation")

  # Quatre issues, et chacune mérite son écran — c'est tout l'intérêt d'un jeton
  # qui survit à sa validité :
  #   [user, :valid]   — le lien est bon, on pose le mot de passe ;
  #   [user, :expired] — trop tard, mais on sait qui : un bouton suffit ;
  #   [user, :used]    — le mot de passe a déjà été posé (le sel a changé),
  #                      donc le compte existe : il n'y a qu'à se connecter ;
  #   [nil,  :unknown] — signature cassée ou compte disparu.
  def self.resolve_invitation_token(token)
    payload = invitation_message_verifier.verified(token.to_s, purpose: :invitation)
    return [ nil, :unknown ] unless payload.is_a?(Hash)

    user = find_by(id: payload["id"])
    return [ nil, :unknown ] if user.nil?
    return [ user, :used ] unless user.password_salt&.last(10) == payload["salt"]
    return [ user, :expired ] if Time.zone.at(payload["at"].to_i) + INVITATION_TOKEN_EXPIRES_IN < Time.current

    [ user, :valid ]
  end
  # Virtuel : champ « mot de passe actuel » du formulaire de changement (#26).
  attr_accessor :current_password
  has_many :sessions, dependent: :destroy
  has_many :login_codes, dependent: :delete_all # ISC-1554 — connexion sans mot de passe
  has_many :oauth_authorization_codes, dependent: :delete_all # MCP — codes de consentement OAuth (10 min)
  has_many :memberships, dependent: :destroy
  has_many :hubs, through: :memberships
  has_many :notes, dependent: :destroy
  has_many :personal_reminders, dependent: :delete_all # « Mes tâches » — rappels personnels
  has_many :drafts, dependent: :destroy
  has_many :push_subscriptions, dependent: :destroy
  has_many :group_memberships, dependent: :destroy
  has_many :project_visits, dependent: :delete_all
  # #1262 (ISC-1320) — les marqueurs « lu » des salons. `delete_all` comme les
  # visites : ce sont des lignes de seuil, sans callback ni dépendance.
  has_many :campfire_reads, dependent: :delete_all
  has_many :thread_reads, dependent: :delete_all # #1444
  has_many :thread_unfollows, dependent: :delete_all
  has_many :saved_messages, dependent: :delete_all # 2026-11-04 — « Garder de côté »
  has_many :groups, through: :group_memberships
  has_many :mutes, foreign_key: :muter_id, dependent: :destroy
  has_many :channel_mutes, dependent: :delete_all                 # #1447 — canaux en sourdine
  has_many :channel_favorites, dependent: :delete_all             # 2026-12-23 — favoris de la Messagerie
  has_many :muted_by, class_name: "Mute", foreign_key: :muted_id, dependent: :destroy
  has_many :nova_usage_events, dependent: :nullify # ISC-106 (triggering user attribution)
  belongs_to :member, optional: true # ISC-208 — requis pour les humains (validé ci-dessous), null pour les IA

  # ISC-208 — « un utilisateur est un membre avec accès ». Tout User humain sans
  # Member s'en voit provisionner un (même email), au niveau modèle, pour que
  # TOUS les chemins de création (invitation, promotion, seed) restent valides.
  before_validation :ensure_member, if: -> { kind == "human" && member_id.blank? && email_address.present? }
  validate :member_matches_kind
  has_many :mail_signatures, dependent: :delete_all
  has_many :interface_grants, dependent: :destroy # ISC-202 (accès constellation)
  has_many :api_tokens, dependent: :destroy # ISC-371 (jetons personnels, Compte & réglages)
  has_many :email_aliases, class_name: "UserEmailAlias", dependent: :destroy # #549 (emails des comptes absorbés)

  # 2026-10-21 — le compte qui porte cette adresse : la sienne, ou une adresse
  # SECONDAIRE confirmée de son Member (voir `MemberEmail`). Les traces de fusion
  # (`email_aliases`) n'ouvrent PAS la porte (décision #549) : elles ne servent
  # qu'à reconnaître un email entrant.
  def self.find_by_any_email(email)
    email = email.to_s.strip.downcase
    return nil if email.blank?

    find_by(email_address: email) ||
      where(member_id: MemberEmail.confirmed.where(email: email).select(:member_id)).first
  end

  # `authenticate_by` pour toutes les adresses de la personne, avec la même
  # garde de temps : sans compte, on hache quand même le mot de passe, pour que
  # la réponse ne dise pas, par sa durée, si l'adresse est connue.
  def self.authenticate_by_any_email(email, password)
    return nil if email.blank? || password.blank?

    if (user = find_by_any_email(email))
      user.authenticate(password) || nil
    else
      new(password: password)
      nil
    end
  end

  # #549 — fusion de deux comptes en double (Basecamp Adminland « Merge people »).
  # `self` = survivant, `other` = absorbé. Définitive. Le geste vit au modèle
  # (leçon spine) ; toute la mécanique — registres exhaustifs + probe — est dans
  # UserMerge.
  def merge_into!(other, actor:)
    UserMerge.new(survivor: self, absorbed: other, actor: actor).perform!
  end

  # Décision #549 (6) : un User est GLOBAL — la fusion touche TOUS ses hubs. Un
  # admin de hub n'engage que ce qui reste dans son périmètre : les comptes ne
  # doivent appartenir qu'à `hub` ; sinon, superadmin uniquement. Renvoie les
  # comptes HORS de portée de `actor` (vide = la fusion lui est permise). Partagé
  # par l'écran Adminland et l'API (parité interface ↔ API, 2026-10-05).
  def self.merge_out_of_reach(actor:, hub:, people:)
    return [] if actor.superadmin?
    people.select { |u| u.hubs.where.not(id: hub.id).exists? }
  end

  # Le récapitulatif chiffré AVANT de fusionner (#549) — ce que le geste toucherait.
  def merge_preview(other)
    UserMerge.new(survivor: self, absorbed: other, actor: nil).preview
  end

  # P.1 (mandat Michael 2026-07-09), révisé Epic #355 P6 (critère verrouillé
  # 2026-07-14) — INVARIANT MODÈLE : « tout membre de l'équipe a accès à My
  # Semisto ». Le gate étant désormais l'ADHÉSION (plus `portal_enabled`), un User
  # humain relié à un Member reçoit une adhésion dans chaque hub où il a un accès
  # staff (parité Member.backfill_from_users!). Idempotent, jamais pour Nova.
  after_save :ensure_member_enrollments, if: -> { kind == "human" && saved_change_to_member_id? }
  # #98 — une fiche qui reçoit son compte (création, inscription, invitation,
  # rattachement) perd les adresses secondaires posées par d'autres avant lui.
  after_save -> { member.forget_addresses_set_by_others! }, if: -> { saved_change_to_member_id? && member }

  # ISC-202 — cet utilisateur détient-il un grant pour `interface` ? Les interfaces
  # hub-scopées vérifient le hub donné (défaut : Current.hub) ; les interfaces
  # globales (planto) ignorent le hub. Une seule requête. Projecto n'est JAMAIS
  # granté — c'est la Membership qui le gouverne (ISC-203).
  def granted?(interface, hub: nil)
    key = interface.to_s
    return false unless InterfaceGrant::INTERFACES.include?(key)
    # Vitesse (2026-10-19) — droits déjà chargés (le cadre les charge une fois
    # pour toutes ses apps) : on les lit en mémoire, même règle.
    if interface_grants.loaded?
      hub_id = InterfaceGrant::GLOBAL_INTERFACES.include?(key) ? nil : (hub || Current.hub)&.id
      return interface_grants.any? { |g| g.interface == key && g.hub_id == hub_id }
    end
    scope = interface_grants.for_interface(key)
    scope = if InterfaceGrant::GLOBAL_INTERFACES.include?(key)
      scope.where(hub_id: nil)
    else
      scope.where(hub_id: (hub || Current.hub)&.id)
    end
    scope.exists?
  end

  # « Vu en ligne » de l'app INTERNE — présence throttlée. Un battement de cœur,
  # PAS un changement métier : on écrit au plus une fois toutes les SEEN_THROTTLE
  # via `update_column` (ni `updated_at`, ni validations, ni callbacks — sinon on
  # rejouerait la validation avatar/Member à chaque requête). Le portail My Semisto
  # a son propre sujet (Member) et n'appelle jamais ceci (scope = users internes).
  SEEN_THROTTLE = 5.minutes

  def record_seen!(now = Time.current, throttle: SEEN_THROTTLE)
    return if last_seen_at && last_seen_at > now - throttle
    update_column(:last_seen_at, now) # rubocop:disable Rails/SkipsModelValidations
  end

  # « En ligne » (Michael, 2026-10-14) — la pastille verte des Messages directs.
  # Un onglet de Terranova OUVERT ET VISIBLE bat toutes les minutes
  # (`presence_controller.js` → OnlinePresencesController), avec un throttle plus
  # court que celui des requêtes : la présence se lit alors à la minute près,
  # et INLINE laisse passer un battement manqué. Onglet fermé ou caché, la
  # pastille s'éteint au plus tard INLINE après le dernier battement.
  PRESENCE_THROTTLE = 50.seconds
  INLINE = 3.minutes

  scope :online, ->(now = Time.current) { where(last_seen_at: (now - INLINE)..) }

  def online?(now = Time.current) = last_seen_at.present? && last_seen_at >= now - INLINE

  # ISC-919 (#1045) — « n'a JAMAIS rejoint ». Les DEUX signaux, et c'est le fond
  # de la portée : `last_seen_at` est écrit de façon throttlée juste au-dessus
  # (donc il peut manquer à qui vient d'entrer), tandis qu'une `Session` prouve
  # une vraie connexion et survit à la fermeture de l'onglet. Un seul des deux
  # laisserait dans la liste d'accueil quelqu'un qui a déjà son mot de passe.
  scope :never_joined, -> { where(last_seen_at: nil).where.missing(:sessions) }

  # #76 — uploaded avatar (falls back to coloured initials when absent). Simple
  # upload, no cropper; the square variant is built at render time.
  has_one_attached :avatar
  AVATAR_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  AVATAR_MAX_BYTES = 5.megabytes
  validate :avatar_must_be_a_reasonable_image

  def muted_user_ids = mutes.pluck(:muted_id)
  def mutes?(other) = mutes.exists?(muted_id: other&.id)

  # "Shhh…" (ISC-197) — global silence. When silenced, the calm notify pipeline
  # skips this user entirely until they un-silence ("Silencing notifications" off).
  def notifications_silenced? = notifications_silenced_at.present?
  def silence_notifications! = update!(notifications_silenced_at: Time.current)
  def unsilence_notifications! = update!(notifications_silenced_at: nil)

  # ISC-189 — boost notifications are opt-in ("Notify me about new boosts every
  # 3 hours"). Off by default: boosts stay quiet unless the user asks to hear
  # about them. The 3h coalescing still applies on top (calm engine, ISC-44).
  def boost_notifications? = boost_notifications
  def enable_boost_notifications!  = update!(boost_notifications: true)
  def disable_boost_notifications! = update!(boost_notifications: false)

  # #108 (Basecamp art. 1177 "Work Can Wait") — the "Quoi" (What) axis. Kinds the
  # user can toggle on the notifications page. "boost" lives in the same UI block
  # but is persisted on its own column (boost_notifications), so it is excluded
  # here to avoid a duplicate setting.
  # #600 — « todo_completed » y figure parce que cet écran énumère ses kinds
  # explicitement : un canal qu'on peut recevoir doit pouvoir se couper.
  # 2026-12-16 — « registration » (nouvelle inscription Academy) ne parle qu'à
  # l'équipe Academy : la case n'est montrée qu'à qui a la lentille
  # (`mutable_notification_kinds`).
  MUTABLE_NOTIFICATION_KINDS = %w[mention comment assignment checkin todo_completed registration mail_message mail_received].freeze
  ACADEMY_NOTIFICATION_KINDS = %w[registration].freeze
  # A new email in a conversation given to me, or in my own mailbox: for the Mail
  # lens only.
  MAIL_NOTIFICATION_KINDS = %w[mail_message mail_received].freeze

  # Les types que CETTE personne peut couper (l'écran « Quoi »). Enregistrer
  # l'écran ne touche que ceux-là : un type caché garde son état.
  def mutable_notification_kinds
    hidden = []
    hidden += ACADEMY_NOTIFICATION_KINDS unless interface_grants.for_interface("academio").exists?
    hidden += MAIL_NOTIFICATION_KINDS unless interface_grants.for_interface("mail").exists?
    MUTABLE_NOTIFICATION_KINDS - hidden
  end

  def keep_notification_kinds!(kept)
    shown = mutable_notification_kinds
    hidden_muted = Array(muted_notification_kinds) - shown
    self.muted_notification_kinds = (shown - Array(kept).map(&:to_s)) + hidden_muted
  end

  # Does this user still want to hear about `kind`? Boost defers to its opt-in
  # column; every other kind is notify-by-default unless explicitly muted. Kinds
  # outside the mutable set (hill_chart, card_added, document…) are never muted.
  def notifies_kind?(kind)
    k = kind.to_s
    return boost_notifications? if k == "boost"
    !Array(muted_notification_kinds).include?(k)
  end

  # #108 — the "Quand" (When) axis. True when quiet hours are on AND either the
  # local day is not a worked day (#132 — deferred all day) OR the user's local
  # clock (their timezone) is inside the quiet window. Handles overnight windows
  # (e.g. 22:00 → 07:00). Suspends push only; the in-app notification is still
  # created for later consultation.
  def in_quiet_hours?(now = Time.current)
    return false unless quiet_hours_enabled?
    local = now.in_time_zone(timezone.presence || Time.zone.name)
    # #132 — un jour non coché (non travaillé) est calme toute la journée.
    return true unless works_on?(local.wday)
    return false unless quiet_hours_start && quiet_hours_end
    cur = local.hour * 60 + local.min
    from = quiet_hours_start.hour * 60 + quiet_hours_start.min
    to   = quiet_hours_end.hour * 60 + quiet_hours_end.min
    from <= to ? (cur >= from && cur < to) : (cur >= from || cur < to)
  end

  # #132 — jours travaillés cochés dans les heures calmes (wday Ruby : 0 = dimanche).
  def works_on?(wday) = Array(quiet_hours_days).map(&:to_i).include?(wday.to_i)

  # #132 — portée restreinte : seuls les kinds directs (mention/assignation) et les
  # pings (hors notify!) traversent ; le reste (commentaires, boosts, rappels…) est tu.
  def notification_scope_restricted? = notification_scope == "mentions_only"
  def allows_kind_in_scope?(kind)
    !notification_scope_restricted? || DIRECT_NOTIFICATION_KINDS.include?(kind.to_s)
  end

  # #132 (Basecamp art. 1177) — portée globale des notifications. "all" = tout ;
  # "mentions_only" = seulement pings, @mentions et assignations directes.
  NOTIFICATION_SCOPES = %w[all mentions_only].freeze

  # Les kinds qui passent TOUJOURS, même en portée restreinte (les pings sont un
  # sous-système distinct, hors de ce choke point notify!).
  # ISC-1043 (#1161) — `cancelled` en fait partie : on ne laisse personne venir
  # à une réunion annulée. Une personne en portée « mentions seulement » est
  # prévenue quand même, exactement comme pour une assignation. Le
  # RÉTABLISSEMENT, lui, n'y est pas : « finalement on maintient » est une bonne
  # nouvelle qui peut attendre le fil, pas une interruption.
  DIRECT_NOTIFICATION_KINDS = %w[mention assignment cancelled mail_review mail_reviewed follow_up].freeze

  # #26 — Account & Settings. Locales the UI offers; the picker (and the
  # validation) are both keyed off this single list.
  LOCALES = %w[fr en].freeze
  # Display preference applied at render time (Basecamp art. 1157). "24h" (EU
  # default) or "12h" (AM/PM).
  TIME_FORMATS = %w[24h 12h].freeze

  # ── #894 — LA TEINTE DE FOND PERSONNELLE ────────────────────────────────────
  #
  # Une palette FERMÉE, et c'est le cœur de la fonctionnalité plutôt qu'une
  # restriction qu'on s'imposerait par prudence. Un champ de couleur libre
  # produirait des fonds noirs ou fluo sur lesquels le texte `loam-700` et les
  # surfaces blanches de l'app deviennent illisibles : ce serait un défaut
  # d'accessibilité offert sous le nom de liberté.
  #
  # Toutes les teintes sont PÂLES (luminosité ≥ 93 %) et se lisent contre le
  # texte principal `--color-loam-700` (#332d25) à plus de 12:1 — trois fois le
  # seuil AA. Le test `background_tint_contrast_test.rb` le MESURE à chaque
  # passage : ajouter une teinte trop sombre fait rougir le banc, on ne juge pas
  # à l'œil.
  #
  # La clé est stockée, pas l'hexadécimal (cf. la migration). `nil` = le fond par
  # défaut de l'app (`--color-canvas`), et c'est ainsi qu'on revient en arrière.
  BACKGROUND_TINTS = {
    "brume"    => "#eef2f6", # bleu-gris pâle
    "ciel"     => "#eaf3f5", # cyan pâle
    "mousse"   => "#eef4ec", # vert pâle
    "lin"      => "#f9f5ea", # ivoire chaud
    "argile"   => "#f8efe9", # terre cuite pâle
    "bruyere"  => "#f8eef1", # rose pâle
    "prune"    => "#f2eff6", # violet pâle
    "pierre"   => "#f1f1ef"  # gris neutre
  }.freeze

  BACKGROUND_TINT_KEYS = BACKGROUND_TINTS.keys.freeze

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :kind, inclusion: { in: %w[human ai] }
  validates :notification_scope, inclusion: { in: NOTIFICATION_SCOPES } # #132
  validates :email_address, presence: true, uniqueness: { case_sensitive: false }
  # 2026-10-21 — une adresse SECONDAIRE (voir `MemberEmail`) appartient déjà à
  # quelqu'un : elle ne devient pas l'adresse d'un autre compte, ni la principale
  # par ce chemin (« Rendre principale » fait l'échange proprement).
  validate :email_address_not_secondary
  # Le Member suit son compte : sans ça, changer son adresse dans « Mon compte »
  # laissait l'ancienne au Member — connexion My Semisto et adhésion divergeaient.
  after_update :sync_member_email, if: -> { saved_change_to_email_address? && member }
  # An address changed here was not proved yet: see `proven_emails`.
  before_update -> { self.email_unproven = true }, if: :will_save_change_to_email_address?
  validates :locale, inclusion: { in: LOCALES }
  validates :time_format, inclusion: { in: TIME_FORMATS }
  # `allow_nil` et pas `allow_blank` : `nil` est le défaut, `""` serait une
  # valeur bricolée qu'on refuse comme n'importe quelle autre hors palette.
  validates :background_tint, inclusion: { in: BACKGROUND_TINT_KEYS }, allow_nil: true
  # Timezone is optional; when set it must be a real IANA/Rails zone.
  validates :timezone, inclusion: { in: ActiveSupport::TimeZone::MAPPING.keys }, allow_blank: true

  # The addresses this person showed are theirs, to recognise them in another
  # app (`Terranova::Discussions`): never one only typed in, which could be a
  # colleague's.
  def proven_emails
    secondary = member ? member.secondary_emails.confirmed.pluck(:email) : []
    [ (email_address unless email_unproven?), *secondary ].compact
  end

  # A sign-in code sent to this address came back.
  def email_proven!(address)
    update_columns(email_unproven: false, updated_at: Time.current) if email_unproven? && address == email_address
  end

  # L'hexadécimal de la teinte choisie, ou `nil` s'il n'y en a pas. Passer par
  # ici plutôt que par `BACKGROUND_TINTS[background_tint]` dans la vue : une
  # valeur devenue obsolète (teinte retirée de la palette) rend `nil`, donc le
  # fond par défaut — jamais une couleur vide qui blanchirait la page.
  def background_tint_color = BACKGROUND_TINTS[background_tint]

  # ── #1063 (ISC-967) — LE NOM D'UN UTILISATEUR, EN TROIS MÉTHODES ───────────
  #
  # `display_name` est le point de propagation du nom dans TOUTE l'application :
  # le partial d'avatar, les listes de personnes, les assignés, les @mentions
  # en dépendent sans le savoir. C'est précisément pour ça qu'on change son sens
  # ici plutôt que d'aller retoucher cent écrans un par un — et précisément pour
  # ça que les trois surfaces qui ne doivent PAS suivre (écrans d'identité,
  # sorties de l'application, API) appellent `full_name` explicitement.
  #
  # Décision Michael du 2026-09-02 : « l'équipe n'est pas grande, le prénom
  # suffira pour savoir qui est qui ». Les homonymes ne sont pas désambiguïsés —
  # si deux prénoms identiques apparaissent un jour, ce sera une autre issue.

  # Le nom composé BRUT — `nil` quand les deux moitiés manquent, et aucun repli
  # vers l'e-mail. C'est ce qu'on recopie dans un champ « nom » d'un autre modèle
  # (`Member#name`, ISC-969) et ce que le scan de @mentions cherche dans un
  # texte : y glisser une adresse e-mail écrirait une adresse dans un champ nom.
  # Jamais d'espace orphelin — une moitié absente est absente, pas vide.
  def composed_name = [ first_name, last_name ].filter_map { |part| part.to_s.strip.presence }.join(" ").presence

  # « Prénom Nom ». Repli sur l'e-mail, jamais une chaîne vide : un nom vide à
  # l'écran est un trou dont on ne sait pas s'il est un défaut ou une absence.
  def full_name = composed_name || email_address

  # Le PRÉNOM — le défaut de l'interface depuis #1063. Replis en cascade :
  # prénom, puis nom complet (quelqu'un qui n'a qu'un nom de famille s'affiche
  # par lui), puis e-mail.
  def display_name = first_name.to_s.strip.presence || full_name

  # Écrit « Prénom Nom » en UNE fois, avec le découpage de la reprise (au premier
  # espace). Les appelants qui n'ont qu'un nom complet sous la main — l'import
  # legacy, une ligne d'invitation qui ne remplit qu'un champ — passent par ici
  # plutôt que de recopier une règle de découpage qui divergerait au premier
  # nom composé.
  def full_name=(value)
    self.first_name, self.last_name = UserNameBackfill.split(value)
  end

  # ── #823 — « Out of Office » : l'absence datée, VISIBLE des autres ──────────
  #
  # Le silence (Shhh) et les heures calmes disent « ne me dérange pas maintenant »
  # et ne se lisent que de l'intérieur. L'absence, elle, s'adresse aux AUTRES :
  # elle explique pourquoi la tâche qu'on vient d'assigner ne bougera pas avant
  # le 12. Elle ne coupe RIEN — les notifications de l'absent·e sont inchangées
  # (AC 4 de #823 ; écart assumé avec Basecamp, qui suspend aussi les
  # sollicitations — à décider séparément, ça touche tout `notify!`).
  #
  # Bornes INCLUSES des deux côtés : « du 5 au 12 » se lit comme on l'écrit, et
  # l'absent revient le 13.
  validate :away_dates_hold_together

  def away_on?(date = Date.current)
    away_from.present? && away_until.present? && date >= away_from && date <= away_until
  end

  def away? = away_on?

  # Le jour du RETOUR, pas celui de la fin d'absence : « de retour le 13 » est ce
  # qu'on veut savoir, « absent jusqu'au 12 » demande une soustraction mentale.
  def away_return_on = away_until&.next_day


  # Strftime fragment for the user's preferred clock — fed to views so the
  # display preference (#26) actually reaches the rendered output.
  def time_format_pattern = time_format == "12h" ? "%-I:%M %p" : "%H:%M"

  # Handle used in @mentions: the email local-part, e.g. m.brasseur@… -> @m.brasseur.
  def handle = email_address.to_s.split("@").first.to_s.downcase

  # ISC-614 — la PÉRIODE CALME avant l'arrivée des membres (demande Michael,
  # 2026-08-19) : pendant qu'il configure projets et tâches, aucun email de
  # notification ne doit partir vers un membre autre que lui. Levée AUTOMATIQUE
  # le 5 septembre 2026 (les membres commencent après le 4) — un interrupteur à
  # rallumer à la main serait un silence qui survit à sa raison. Les gestes
  # délibérés (« Envoyer un lien de connexion », reset self-service) et les
  # emails métier (Academy, pépinière, devis, cotisations) ne passent PAS par
  # ce garde : ce sont des flux d'affaires, pas des notifications d'activité.
  QUIET_EMAIL_UNTIL = Date.new(2026, 9, 4)
  # Les adresses réelles viennent de l'environnement (dépôt public) ; la valeur
  # par défaut est celle des tests.
  QUIET_EMAIL_EXEMPT = ENV.fetch("QUIET_EMAIL_EXEMPT", "m.brasseur@exemple.org,michael@brasseur.exemple.org").split(",").map(&:strip).freeze

  def self.quiet_email_period? = Date.current <= QUIET_EMAIL_UNTIL

  # Qui reçoit les retours du bouton « Feedback » (décision Michael, 2026-10-17) :
  # les demandes d'amélioration lui arrivent en message
  # direct dans la Messagerie. `FEEDBACK_RECIPIENT_EMAIL` le change sans déploiement.
  FEEDBACK_RECIPIENT_EMAIL = "m.brasseur@exemple.org"
  def self.feedback_recipient = find_by(email_address: ENV.fetch("FEEDBACK_RECIPIENT_EMAIL", FEEDBACK_RECIPIENT_EMAIL))

  # Les écrans PAS ENCORE PRÊTS (Michael, 2026-10-28) : « Rapports » et « La
  # totale » n'ont plus d'entrée que dans le menu du compte de la My Bar, et
  # seulement pour ces comptes-là, le temps de les finir.
  PREVIEW_EMAILS = ENV.fetch("PREVIEW_EMAILS", "m.brasseur@exemple.org").split(",").map { _1.strip.downcase }.freeze
  def preview_screens? = PREVIEW_EMAILS.include?(email_address.to_s.downcase)

  # Interrogeable par EMAIL, avant même que le compte existe : l'écran Membres
  # doit savoir quoi promettre dans sa confirmation (« recevra un lien » est un
  # mensonge quand le mail se tait) alors qu'il n'a encore qu'une fiche membre.
  def self.quiet_email_for?(email_address) = quiet_email_period? && !QUIET_EMAIL_EXEMPT.include?(email_address)

  def quiet_email? = self.class.quiet_email_for?(email_address)
  def ai? = kind == "ai"
  # #783 — le pendant explicite de `ai?`. Une page qui compte « les membres »
  # d'un projet compte des humains : Nova est membre de chacun, et l'inclure
  # ferait mentir le compte partout où il est rendu.
  def human? = kind == "human"

  NOVA_EMAIL = "nova@terranova.semisto.org".freeze

  # Le membre d'équipe IA (un seul compte global).
  #
  # Lu BEAUCOUP plus souvent qu'écrit : `Project#ensure_nova_membership` l'appelle
  # à chaque création de projet. `find_or_create_by!` ouvre une transaction
  # d'écriture même quand le compte existe déjà — et sous concurrence (workers de
  # test parallèles, requêtes simultanées) deux transactions se bloquaient
  # mutuellement sur `index_users_on_email_address` : `PG::TRDeadlockDetected`.
  #
  # On lit d'abord, on n'écrit qu'à défaut, et on rattrape la course perdue en
  # relisant. Le chemin normal ne prend plus aucun verrou d'écriture.
  # #1063 — `first_name: "Nova"` et pas de nom de famille : Nova s'appelle Nova
  # partout, à l'écran comme dans l'API, parce que ses deux méthodes de nom
  # (`display_name` = prénom, `full_name` = « Prénom Nom » réduit au prénom seul)
  # rendent la même chaîne. C'est le cas limite qui casse un découpage naïf.
  def self.nova
    find_by(email_address: NOVA_EMAIL) || create!(
      email_address: NOVA_EMAIL, first_name: "Nova", kind: "ai", password: SecureRandom.hex(24)
    )
  rescue ActiveRecord::RecordNotUnique
    find_by!(email_address: NOVA_EMAIL)
  end

  # ISC-627 (art. 1074 §5.1) — QUI peut pinguer QUI, dans ce hub.
  #
  # Un **admin** peut pinguer tout le hub. Un **non-admin** ne peut pinguer que
  # les personnes avec qui il partage au moins un projet, plus les admins (plus
  # Nova, qui est joignable de partout par construction).
  #
  # La règle vit ICI et non dans un contrôleur, et ce déplacement est le cœur de
  # #771 : elle habitait `NotificationsSidebar#pingable_users`, c'est-à-dire la
  # couche qui rend les ÉCRANS — pendant que `Api::V1::PingsController#create`
  # acceptait n'importe quel membre du hub. Une règle de permission écrite dans
  # la vue est une règle que l'API contourne ; la leçon est déjà consignée sur ce
  # projet (le QG singleton, #731 : une garde contrôleur seule est contournable
  # par l'API polymorphe).
  #
  # Rendu en SCOPE et non en prédicat : les deux appelants en ont besoin sous les
  # deux formes — la sidebar liste, l'API vérifie — et un scope donne les deux
  # sans deuxième implémentation (`.exists?(id)` pour la vérification).
  scope :pingable_by, ->(user, hub) {
    next none unless user && hub

    if Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
      hub.users.where.not(id: user.id).by_name
    else
      my_projects = ProjectMembership.where(user_id: user.id, project_id: hub.projects.select(:id)).select(:project_id)
      shares    = ProjectMembership.where(project_id: my_projects).distinct.pluck(:user_id)
      admins      = hub.memberships.where(role: "admin").pluck(:user_id)
      hub.users.where(id: (shares + admins + [ User.nova.id ]).uniq - [ user.id ]).by_name
    end
  }

  # #1063 — L'ORDRE DES LISTES DE PERSONNES, INCHANGÉ.
  #
  # C'est toujours l'ordre alphabétique du nom complet — « Anne Dupont » avant
  # « Marie Legrand » — mais lu dans les colonnes VIVANTES. Garder `order(:name)`
  # aurait trié sur une colonne gelée au jour de la migration : tous les comptes
  # créés ensuite y sont NULL, donc empilés en fin de liste dans l'ordre des
  # identifiants. Un tri qui se dégrade en silence à chaque nouvelle personne.
  #
  # Ce N'EST PAS le passage à un tri par nom de famille : c'est le même ordre
  # qu'aujourd'hui, calculé là où la donnée est encore juste. Basculer sur
  # `last_name` serait une décision à prendre, pas un effet de bord (#1063,
  # hors périmètre explicite).
  scope :by_name, -> { order(:first_name, :last_name) }

  # #1063 — CHERCHER UNE PERSONNE PAR SON NOM, en SQL.
  #
  # Le nom complet n'est plus une colonne : il se compose. `CONCAT_WS` saute les
  # `NULL` tout seul — « Nova », sans nom de famille, ne devient pas « Nova  »
  # avec un espace orphelin qu'aucune recherche ne trouverait. Chercher « Brasseur »
  # comme « Michael Brasseur » trouve, parce que le motif est cherché DANS le
  # composé et pas dans chaque moitié séparément.
  FULL_NAME_SQL = "TRIM(BOTH ' ' FROM CONCAT_WS(' ', users.first_name, users.last_name))".freeze

  scope :name_or_email_like, ->(reason) {
    where("#{FULL_NAME_SQL} ILIKE :l OR users.email_address ILIKE :l", l: reason)
  }

  # Square variant used by shared/_avatar (built lazily at render time).
  def avatar_variant = avatar.variant(resize_to_fill: [ 160, 160 ])

  private

  # #823 — une absence est un INTERVALLE : une seule borne ne dit rien, et une
  # borne de fin antérieure au début décrirait un retour avant le départ.
  def away_dates_hold_together
    return if away_from.blank? && away_until.blank?

    errors.add(:away_until, :blank) if away_from.present? && away_until.blank?
    errors.add(:away_from, :blank) if away_until.present? && away_from.blank?
    if away_from.present? && away_until.present? && away_until < away_from
      errors.add(:away_until, :greater_than_or_equal_to, count: away_from)
    end
  end

  # P.1 révisé P6 — enrôle le Member de ce staff dans chaque hub de ses accès
  # (le gate My Semisto = adhésion). Idempotent.
  def ensure_member_enrollments
    return unless member
    memberships.each do |ms|
      MemberEnrollment.ensure_for!(member, ms.hub_id)
    end
  end

  # ISC-208 — provisionne (ou relie) le Member de cet humain par email.
  def ensure_member
    # Une adresse secondaire en attente n'appartient encore à personne pour la
    # connexion, mais elle est réservée : la validation dira non, sans exception.
    return if MemberEmail.exists?(email: email_address.to_s.strip.downcase)

    self.member = Member.find_by_any_email(email_address) || Member.find_or_create_by!(email: email_address) do |m|
      # ISC-969 — `Member` garde son champ unique, et on continue d'y écrire le
      # NOM COMPLET. Le scinder est un autre chantier, avec une autre population
      # (beaucoup d'adhérents ASBL ne sont pas des utilisateurs). `composed_name`
      # et non `full_name` : un compte sans nom laissait `Member#name` à `nil`,
      # et il doit continuer — le repli e-mail de `full_name` écrirait une
      # adresse dans un champ qui s'appelle « nom ».
      m.name = composed_name
      m.locale = locale.presence || "fr"
    end
  end

  def email_address_not_secondary
    return if email_address.blank? || !will_save_change_to_email_address?
    normalized = email_address.to_s.strip.downcase
    errors.add(:email_address, :secondary_taken) if MemberEmail.exists?(email: normalized)
    if member_id && Member.where(email: normalized).where.not(id: member_id).exists?
      errors.add(:email_address, :taken)
    end
  end

  def sync_member_email
    before, after = saved_change_to_email_address
    member.update!(email: after) if member.email == before
  end

  # ISC-208/209 — un humain DOIT avoir un Member ; une IA (Nova) ne DOIT jamais en avoir.
  def member_matches_kind
    if kind == "human"
      errors.add(:member_id, :blank) if member_id.blank?
    elsif kind == "ai"
      errors.add(:member_id, :present) if member_id.present?
    end
  end

  # #76 — reject a non-image or oversized avatar with a friendly error (never 500).
  def avatar_must_be_a_reasonable_image
    return unless avatar.attached?

    unless AVATAR_CONTENT_TYPES.include?(avatar.content_type)
      errors.add(:avatar, I18n.t("errors.avatar.invalid_type"))
    end
    if avatar.byte_size.to_i > AVATAR_MAX_BYTES
      errors.add(:avatar, I18n.t("errors.avatar.too_large"))
    end
  end

  public

  # ── Choix d'affichage d'un ÉCRAN (ISC-163, généralisé ISC-468) ─────────────
  #
  # « Événements / Événements et tâches » pour un calendrier, « En liste / En
  # cartes » pour un jeu de listes : chez eux ces choix se SAUVENT (leur menu
  # poste un PUT `display=…`, il ne met rien dans l'URL). Chez nous ça vivait
  # dans l'URL, donc quitter l'écran l'oubliait.
  #
  # Par utilisateur, parce que « ce que je veux voir » n'a pas à changer ce que
  # les autres voient. Par écran, parce qu'on peut vouloir les tâches sur le
  # chantier et pas sur le calendrier du hub. La clé porte donc son écran :
  # `schedule:<id>`, `todoset:<id>`.
  def view_preference(key) = view_preferences[key.to_s]

  def remember_view_preference!(key, value)
    return if view_preferences[key.to_s] == value
    update_column(:view_preferences, view_preferences.merge(key.to_s => value))
  end

  # #1192 (ISC-1217) — LE MÊME RANGEMENT, MAIS POUR UN ÉCRAN QUI ÉCRIT DES
  # MORCEAUX.
  #
  # `remember_view_preference!` ci-dessus remplace une valeur ENTIÈRE (« liste »
  # ou « cartes ») : un lire-modifier-écrire y est sans danger, il n'y a qu'un
  # seul champ et un seul geste à la fois. L'éditeur Conception, lui, pose des
  # DELTAS sur un état composé (un œil de calque, une opacité, un cadenas) et
  # peut le faire depuis deux onglets ; avec `update_column` nu, le dernier
  # écrivain effacerait le réglage du premier sans que rien ne le signale.
  #
  # D'où le verrou de ligne (`with_lock` relit la ligne en `FOR UPDATE`) et la
  # fusion EN PROFONDEUR : deux calques réglés en parallèle se retrouvent tous
  # les deux dans la préférence, et une écriture identique n'écrit rien.
  def merge_view_preference!(key, patch)
    with_lock do
      stored = view_preferences[key.to_s]
      stored = {} unless stored.is_a?(Hash)
      merged = stored.deep_merge(patch.deep_stringify_keys)
      unless merged == stored
        update_column(:view_preferences, view_preferences.merge(key.to_s => merged))
      end
    end
  end
end
