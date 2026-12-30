# ISC-207 — identité globale d'un membre de Semisto : « un utilisateur est un
# membre avec un accès à Terranova ; tous les membres n'ont pas accès. » Base
# future de My Semisto (OTP, wallet Semos). Aucun hub (l'appartenance est portée
# par MemberEnrollment).
class Member < ApplicationRecord
  scope_regime :global # ISC-204/207

  has_many :member_enrollments, dependent: :destroy
  has_many :hubs, through: :member_enrollments
  # Un humain ne peut jamais être orphelin de Member (ISC-208) → on refuse la
  # destruction d'un Member encore rattaché à un User.
  has_one :user, dependent: :restrict_with_error

  # 2026-12-16 (Michael) — une seule porte, my.semisto.org, pour tout le monde.
  # Un membre SANS compte de l'app s'y connecte aussi : par mot de passe
  # (facultatif, choisi par « Mot de passe oublié ? ») ou par code à usage
  # unique envoyé par email. Dès qu'il a un compte, c'est celui du compte qui
  # compte : ces deux voies ne servent plus (voir `signs_in_on_its_own?`).
  has_secure_password validations: false
  # Les validations de `has_secure_password` exigeraient un mot de passe à la
  # création de chaque membre : on garde seulement celles qui ont un sens pour
  # un mot de passe facultatif.
  validates :password, confirmation: true, length: { maximum: ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED }, allow_nil: true
  has_many :login_codes, dependent: :delete_all

  # #98 (sécurité) — les adresses d'une personne qui a un compte ouvrent sa
  # connexion (mot de passe oublié, lien magique) : seule elle les gère, depuis
  # « Mon compte ». Un admin du hub gère celles d'un membre sans compte.
  def adresses_gerees_par_la_personne? = User.exists?(member_id: id)

  # #98 — le jour où la personne reçoit son compte, les adresses secondaires
  # déjà posées sur sa fiche partent toutes, confirmées ou non : avant ce jour
  # elle ne pouvait en ajouter aucune (« Mon compte » n'existait pas pour elle),
  # elles ont donc été posées par d'autres. Gardées, elles ouvriraient la porte
  # de son nouveau compte (connexion, mot de passe oublié) à qui les a posées.
  # Elle rajoute les siennes depuis « Mon compte ».
  def oublier_adresses_posees_par_d_autres!
    ids = secondary_emails.ids
    return 0 if ids.empty?
    MemberEmail.where(id: ids).delete_all
    secondary_emails.reset
    Rails.logger.warn("[adresses_secondaires] compte créé pour le membre ##{id} : #{ids.size} adresse(s) secondaire(s) posée(s) avant le compte retirée(s) (member_emails #{ids.join(", ")})")
    ids.size
  end
  has_many :contacts, dependent: :nullify # inverse de contacts.member_id (lien CRM dérivé)
  has_many :board_mandates, dependent: :nullify # gouvernance — le mandat garde le nom (`full_name`)
  # P.2 — panier pépinière serveur (My Semisto). Purge avec le membre (RGPD).
  has_one :nursery_cart, class_name: "Nursery::Cart", dependent: :destroy
  # Semos (epic #826) — son portefeuille. Un membre qui a eu un portefeuille ne
  # se détruit pas : ses écritures restent au registre (RGPD = anonymisation).
  has_many :semos_accounts, dependent: :restrict_with_error
  # Ses accords à la charte Semos : la preuve de ce qu'il a accepté, gardée.
  has_many :semos_charter_acceptances, dependent: :restrict_with_error
  has_many :semos_redemptions, dependent: :restrict_with_error

  def semos_wallet = SemosAccount.wallet_of(self)
  # Le nom à afficher dans un sélecteur (sondages, 2026-10-22) : une fiche sans
  # nom se montre par son adresse.
  def display_name = name.presence || email

  # 2026-10-28 — « Mon profil » édite le prénom et le nom séparément (Michael).
  # `Member` garde son champ unique `name` (ISC-969) ; quand la personne a un
  # compte, le prénom et le nom vivent sur son `User` — c'est lui que lit le
  # reste de l'application —, sinon on découpe `name` comme la reprise
  # (`UserNameBackfill.split`, au premier espace).
  def first_name = name_parts.first
  def last_name = name_parts.last

  # Écrit les deux moitiés : `name` reçoit le nom composé, et le `User` lié
  # suit au même `save` (voir `sync_user_names`).
  def assign_names(first_name:, last_name:)
    @name_parts = [ first_name.to_s.strip.squeeze(" ").presence, last_name.to_s.strip.squeeze(" ").presence ]
    @names_assigned = true
    self.name = @name_parts.compact.join(" ").presence
  end

  validate :first_name_present, if: -> { @names_assigned }
  after_save :sync_user_names, if: -> { @names_assigned }
  # Base de données botanique (My Semisto) : palettes possédées, palettes reçues en
  # partage, commentaires signés. Tout part avec le membre (RGPD).
  has_many :plant_palettes, class_name: "Plant::Palette", dependent: :destroy
  has_many :plant_palette_shares, class_name: "Plant::PaletteShare", dependent: :destroy
  has_many :shared_plant_palettes, through: :plant_palette_shares, source: :palette
  has_many :plant_comments, class_name: "Plant::Comment", dependent: :destroy
  has_many :plant_thumbs, class_name: "Plant::Thumb", dependent: :destroy
  # Academy (2026-10-22) — sondages. Sa réponse reste au tableau sous le nom
  # qu'il a donné ; ses invitations partent avec lui.
  has_many :poll_responses, dependent: :nullify
  has_many :poll_invitations, dependent: :delete_all
  # 2026-10-23 — les carnets qu'il signe : sa signature part avec lui (RGPD),
  # le carnet reste.
  has_many :carnet_authors, dependent: :delete_all
  has_many :carnet_reads, dependent: :delete_all
  has_many :carnet_thanks, dependent: :delete_all
  # 2026-10-28 — ses annonces de la marketplace des membres.
  has_many :marketplace_listings, dependent: :restrict_with_error
  # 2026-11-03 — les Food Forest Heroes : ses « Ça m'intéresse ».
  has_many :mission_interests, dependent: :delete_all
  has_many :mission_assignments, dependent: :restrict_with_error
  has_many :member_badges, dependent: :delete_all
  has_many :mission_votes, dependent: :delete_all
  has_many :thanks_received, class_name: "MissionThank", foreign_key: :to_member_id, dependent: :delete_all
  has_many :thanks_given, class_name: "MissionThank", foreign_key: :from_member_id, dependent: :delete_all
  has_many :hero_month_votes, foreign_key: :voter_id, dependent: :delete_all
  has_many :mission_updates, foreign_key: :author_id, inverse_of: :author, dependent: :nullify
  belongs_to :welcome_met_by, class_name: "Member", optional: true
  has_many :referent_missions, class_name: "Mission", foreign_key: :referent_id, inverse_of: :referent, dependent: :nullify
  has_many :created_missions, class_name: "Mission", foreign_key: :created_by_id, inverse_of: :created_by, dependent: :nullify
  has_many :marketplace_moderators, dependent: :delete_all # ses rôles de modération
  has_many :marketplace_rewards, dependent: :restrict_with_error
  has_many :marketplace_purchases, class_name: "MarketplaceOrder", foreign_key: :buyer_id, dependent: :restrict_with_error, inverse_of: :buyer
  has_many :marketplace_sales, class_name: "MarketplaceOrder", foreign_key: :seller_id, dependent: :restrict_with_error, inverse_of: :seller
  # Phase 2 : ses propositions et ses demandes restent (sans son nom), ses
  # votes partent avec lui.
  has_many :proposed_carnets, class_name: "Carnet", foreign_key: :proposed_by_id, inverse_of: :proposed_by, dependent: :nullify
  has_many :carnet_requests, dependent: :nullify
  has_many :carnet_request_votes, dependent: :delete_all
  has_many :carnet_team_members, dependent: :delete_all # ses rôles éditoriaux

  # 2026-10-28 — la bio s'écrit dans un éditeur réduit à gras et italique
  # (Michael). On la garde dans sa colonne texte, en HTML restreint à ces seules
  # balises : un titre, une liste ou un lien collés depuis ailleurs redeviennent
  # des paragraphes. Une bio d'avant (texte brut) se lit en paragraphes, sans
  # migration : la conversion se refait à l'affichage et à la prochaine sauvegarde.
  BIO_TAGS = %w[p br strong em b i].freeze
  BIO_BLOCKS = %w[h1 h2 h3 h4 h5 h6 li blockquote pre div].freeze

  before_validation :clean_bio, if: :will_save_change_to_bio?

  def self.clean_bio(value)
    value = value.to_s.strip
    return "" if value.blank?

    html = if value.match?(%r{<(/?[a-z][a-z0-9]*|br)\b[^>]*>}i)
      fragment = Nokogiri::HTML5.fragment(value)
      fragment.css(BIO_BLOCKS.join(",")).each { |node| node.name = "p" }
      Rails::HTML5::SafeListSanitizer.new.sanitize(fragment.to_html, tags: BIO_TAGS, attributes: [])
    else
      value.split(/\r?\n\s*\r?\n/).map { |para|
        "<p>#{para.strip.split(/\r?\n/).map { |line| ERB::Util.html_escape(line) }.join("<br>")}</p>"
      }.join
    end
    bio_plain(html).blank? ? "" : html.strip
  end

  # Texte seul, pour la recherche, les aperçus d'une ligne et la carte.
  def self.bio_plain(html)
    Nokogiri::HTML5.fragment(html.to_s.gsub(%r{<br\s*/?>|</p>}i, " ")).text.squish
  end

  def bio_html = Member.clean_bio(bio).html_safe
  def bio_text = Member.bio_plain(Member.clean_bio(bio))

  # ISC-278 — photo de profil portail (fallback : initiales sur couleur hashée).
  has_one_attached :avatar_image

  normalizes :email, with: ->(e) { e.strip.downcase }
  validates :email, presence: true, uniqueness: { case_sensitive: false }
  # Durcissement : le profil LinkedIn est une adresse http(s), rien d'autre (cf. UrlWeb).
  include UrlWeb
  url_web :linkedin_url
  # 2026-10-21 — ses adresses SECONDAIRES (voir `MemberEmail`). La principale
  # reste `email` : c'est là que partent les notifications.
  has_many :secondary_emails, -> { order(:created_at, :id) }, class_name: "MemberEmail", dependent: :destroy
  validate :email_not_secondary_elsewhere

  # LA personne qui porte cette adresse, principale OU secondaire confirmée.
  # Point de résolution unique : connexion My Semisto, adhésion, inscription,
  # contacts — jamais un `find_by(email:)` nu là où une personne peut avoir
  # plusieurs adresses.
  def self.find_by_any_email(email)
    email = email.to_s.strip.downcase
    return nil if email.blank?

    find_by(email: email) ||
      joins(:secondary_emails).merge(MemberEmail.confirmed).find_by(member_emails: { email: email })
  end

  # Résolution EN LOT (tableaux de contacts) : { adresse => Member } pour toutes
  # les adresses données, principales et secondaires confirmées. Deux requêtes.
  def self.index_by_any_email(emails)
    emails = Array(emails).map { |e| e.to_s.strip.downcase }.reject(&:blank?).uniq
    return {} if emails.empty?

    index = where(email: emails).index_by(&:email)
    MemberEmail.confirmed.where(email: emails - index.keys).includes(:member).each do |me|
      index[me.email] = me.member
    end
    index
  end

  # Toutes les adresses de la personne : la principale d'abord, puis les
  # secondaires confirmées.
  def all_emails = [ email, *secondary_emails.select(&:confirmed?).map(&:email) ]
  validates :locale, presence: true
  # Refonte, étape 4 — l'accueil qui s'ouvre par défaut (voir `Accueil`).
  ACCUEILS = %w[membre travail].freeze
  validates :accueil, inclusion: { in: ACCUEILS }
  # 2026-11-04 — la carte de membre animée, à l'image du membre.
  validates :card_plant, inclusion: { in: MySemisto::MemberCard::PLANTS }
  validates :card_fruit, inclusion: { in: MySemisto::MemberCard::FRUITS }
  validates :card_phrase, length: { maximum: MySemisto::MemberCard::PHRASE_MAX }
  normalizes :card_phrase, with: ->(sentence) { sentence.to_s.squish.delete_prefix("«").delete_suffix("»").strip.presence }

  # `expertise` est TOUJOURS un tableau de chaînes propres — invariant posé au
  # modèle (leçon spine) : l'extraction legacy livre le jsonb en TEXTE brut et
  # l'assigner tel quel rangeait tout le tableau dans UN tag de l'annuaire
  # (bug Michael 2026-07-10). Toute source (form, import, API) passe par ici.
  def expertise=(value)
    super(self.class.normalize_expertise(value))
  end

  def self.normalize_expertise(value)
    case value
    when nil then []
    when Array then value.flat_map { |v| normalize_expertise(v) }
    when String
      stripped = value.strip
      if stripped.start_with?("[")
        parsed = JSON.parse(stripped) rescue nil
        return normalize_expertise(parsed) if parsed.is_a?(Array)
      end
      stripped.empty? ? [] : [ stripped ]
    else [ value.to_s ]
    end
  end

  # ISC-278 — coordonnées de géocodage (Nominatim) : nullable, mais si présentes,
  # dans les plages valides (sinon l'épingle carte de l'annuaire serait aberrante).
  validates :latitude,  numericality: { greater_than_or_equal_to: -90,  less_than_or_equal_to: 90  }, allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true

  # Epic #355 (P6) — LE gate My Semisto : être membre de l'ASBL = avoir une
  # adhésion dans AU MOINS UN hub (décision verrouillée n°1 — jamais de hub codé
  # en dur). Remplace l'opt-in `portal_enabled` (P.0), qui n'est plus consulté
  # nulle part — colonne conservée pour l'historique. Aucune coupure pour
  # cotisation échue (décision n°2) : l'adhésion suffit, en ordre ou pas.
  def asbl_member? = member_enrollments.exists?

  # A paid (or offered) membership covers today in at least one hub: what the
  # « Pépinière » page asks for, stricter than `asbl_member?` (Michael, 2026-12-24).
  def membership_in_order? = member_enrollments.any?(&:in_good_standing?)

  # 2026-10-28 — L'INVITATION À REJOINDRE L'ANNUAIRE. L'annuaire est un opt-in
  # (ISC-213) : un membre de l'ASBL qui n'y figure pas est invité à s'y ajouter,
  # depuis l'accueil et l'annuaire. « Plus tard » la fait taire un mois ; elle
  # revient ensuite, tant que la personne n'y est pas.
  DIRECTORY_INVITE_SNOOZE = 30.days

  def directory_invite? = !visible_in_directory && !directory_invite_snoozed? && asbl_member?

  def directory_invite_snoozed?
    directory_invite_snoozed_at.present? && directory_invite_snoozed_at > DIRECTORY_INVITE_SNOOZE.ago
  end

  # VAGUE DEVIS (réponses 1 et 2 de Michael) — LE PORTEUR D'UN JARDIN A SA PAGE.
  #
  # Le gate du portail était « membre de l'ASBL » (une adhésion quelque part).
  # Or un client qui fait dessiner son jardin n'est pas membre de l'association,
  # et Michael a tranché que le devis part « par courriel avec un lien vers sa
  # page » et qu'il « accepte depuis sa page ». Sans cette seconde porte, « Mon
  # jardin » restait une page que personne ne pouvait ouvrir (relevé du
  # 2026-08-11 : 0 porteur sur 60 projets, page inatteignable).
  #
  # Ce n'est PAS un affaiblissement du gate : porter un projet design est un lien
  # aussi explicite qu'une adhésion — il se pose à la main, projet par projet, et
  # se retire de même (la résolution est live). Ce qu'un porteur non-membre VOIT
  # du portail est restreint à son jardin (voir `MY_SEMISTO_NAV`).
  def design_holder? = ProjectHolder.where(contact_id: Contact.where(member_id: id).select(:id)).exists?

  # 2026-10-27 — STAGIAIRES DU DESIGN LABS : une fiche contact où un hub a coché
  # « Activer la possibilité de marquer son intérêt pour un stage »
  # (`Contact#internship_invited`). Troisième porte du portail, de même nature
  # que les deux autres : un lien posé à la main, résolu live. Ce qu'un tel
  # invité voit du portail se borne à son profil (nav `members_only`).
  def internship_invited? = Contact.invited_to_intern.where(member_id: id).exists?

  def portal_reachable? = asbl_member? || design_holder? || internship_invited?

  # Les hubs qui ont invité la personne : ceux dont le Design Labs la voit dans
  # « Stagiaires », et dont #pole-bureau est prévenu quand elle se rend disponible.
  def internship_hubs = Hub.where(id: Contact.invited_to_intern.where(member_id: id).select(:hub_id))

  # « Un stagiaire doit toujours indiquer sa localisation » (Michael) : la ville
  # ET ses coordonnées, sans quoi l'épingle de la carte des stagiaires manque.
  # Posé au modèle : vider sa ville dans le formulaire du profil doit être
  # refusé tant qu'on reste disponible, pas seulement à l'activation.
  validate :internship_location_present, if: :internship_available?
  before_save :stamp_internship_since, if: :will_save_change_to_internship_available?
  after_update_commit :announce_internship, if: -> { saved_change_to_internship_available? && internship_available? }

  def located? = city.present? && latitude.present? && longitude.present?

  # 2026-11-04 (Michael) — la ville suffit : sa position se calcule toute seule.
  scope :needing_geocode, -> { where.not(city: "").where("members.latitude IS NULL OR members.longitude IS NULL") }

  # Pose latitude/longitude depuis la ville quand elles manquent. Sans effet si
  # la ville est vide, si la position est déjà là, ou si Nominatim ne trouve rien.
  def geocode_city
    # La ville a changé sans que la position suive : l'ancienne est fausse.
    self.latitude = self.longitude = nil if will_save_change_to_city? && !will_save_change_to_latitude?
    return if city.blank? || (latitude.present? && longitude.present?)

    coords = CityGeocoder.call(city)
    self.latitude, self.longitude = coords if coords
  end

  # P6 — bascule du gate : chaque membre `portal_enabled` SANS adhésion reçoit une
  # adhésion adhérent offerte (0 €, jusqu'à fin 2026) dans `hub` — PERSONNE ne perd
  # l'accès à My Semisto au changement de gate. Idempotent (rejouable).
  def self.backfill_enrollments_from_portal!(hub:)
    where(portal_enabled: true).where.missing(:member_enrollments).find_each do |member|
      enrollment = hub.member_enrollments.create!(
        member: member, membership_type: "adherent",
        joined_on: member.portal_enabled_at&.to_date || Date.current
      )
      enrollment.membership_fees.create!(
        hub: hub, source: "offered_manual", status: "paid", paid_at: Time.current,
        starts_on: Date.current, ends_on: [ Date.new(2026, 12, 31), Date.current ].max,
        amount_cents: 0
      )
    end
  end

  # Résout (ou crée) le Member portant cet email — clé naturelle unique, normalisée.
  # Point de résolution UNIQUE réutilisé par les mailers Academio, l'inscription
  # publique et l'importeur des participants (jamais de duplication de cette logique).
  #
  # 2026-10-21 — une adresse SECONDAIRE retrouve aussi sa personne : la Gmail
  # d'un designer qui adhère en ligne rejoint son adhésion, elle n'en crée pas
  # une seconde.
  def self.for_email!(email, name: nil)
    existing = find_by_any_email(email)
    return existing if existing

    find_or_create_by!(email: email.to_s.strip.downcase) do |m|
      m.name   = name.presence
      m.locale = "fr"
    end
  end

  # 2026-12-16 — un membre se connecte lui-même (mot de passe, code) s'il n'a
  # pas de compte de l'app et s'il a accès à son espace membre. Avec un compte,
  # la porte est celle du compte.
  def signs_in_on_its_own? = user.nil? && portal_reachable?

  # Les écrans et emails de connexion parlent d'`email_address` (celui du
  # compte) : un membre y répond avec son adresse principale.
  def email_address = email

  # Le membre qui se connecte lui-même avec cette adresse (principale ou
  # secondaire confirmée), ou nil.
  def self.signing_in_on_its_own(email)
    member = find_by_any_email(email)
    member if member&.signs_in_on_its_own?
  end

  # Même contrat que `User.authenticate_by_any_email` : nil si l'adresse ou le
  # mot de passe ne vont pas, et le même travail (un hachage) dans tous les cas.
  def self.authenticate_by_any_email(email, password)
    return nil if email.blank? || password.blank?

    member = signing_in_on_its_own(email)
    if member&.password_digest.present?
      member.authenticate(password) || nil
    else
      new(password: password)
      nil
    end
  end

  # ISC-208 — promotion membre → utilisateur sans re-saisie.
  def promote_to_user!(password:)
    raise "#{self.class}##{id} a déjà un utilisateur" if user
    # #1063 — `full_name=` découpe « Prénom Nom » au premier espace, comme la
    # reprise : `Member` garde son champ unique, le `User` naît avec ses deux.
    User.create!(email_address: email, full_name: name, locale: locale, kind: "human", member: self, password: password)
  end

  # ISC-228 (volet portail) — anonymisation RGPD d'un membre SANS compte utilisateur.
  # Efface tout le PII du membre (identité + coordonnées + visibilité annuaire +
  # avatar) mais NE DÉTRUIT AUCUN recordable : feedbacks, documents et participations
  # subsistent, simplement détachés de toute donnée personnelle. L'email devient une
  # « pierre tombale » unique et NON ROUTABLE (`.invalid`, RFC 6761) — plus aucun lien
  # de connexion ne peut atteindre un humain. Idempotent.
  #
  # Un membre-staff (rattaché à un `User`) s'anonymise via le circuit User, pas ici
  # (l'identité de login vit sur le User) → on refuse.
  #
  # Semos (ISC-228, epic #826) : les écritures restent au registre — montants,
  # comptes et empreintes intacts — mais leurs textes libres sont neutralisés.
  ANONYMIZED_NAME = "Membre anonymisé"

  def anonymize!
    raise "Member##{id} est rattaché à un User — anonymiser via le circuit User" if user

    update!(
      name: ANONYMIZED_NAME,
      email: "anonymized-#{id}@anonymised.invalid",
      bio: "", city: "", phone: "", linkedin_url: "",
      expertise: [], latitude: nil, longitude: nil,
      visible_in_directory: false
    )
    avatar_image.purge_later if avatar_image.attached?
    SemosEntry.scrub_texts_for!(self)
    self
  end

  # Backfill idempotent (migration + rejeu) : chaque User humain sans Member reçoit
  # son Member (même email/nom) + un enrollment par hub de Membership.
  def self.backfill_from_users!
    User.where(kind: "human", member_id: nil).find_each do |user|
      member = find_or_create_by!(email: user.email_address) do |m|
        m.name = user.composed_name # #1063 — Member garde le NOM COMPLET (ISC-969)
        m.locale = user.locale.presence || "fr"
      end
      user.memberships.each do |membership|
        MemberEnrollment.ensure_for!(member, membership.hub_id)
      end
      user.update_column(:member_id, member.id) # member désormais présent → bypass validation
      member.oublier_adresses_posees_par_d_autres!
    end
  end

  private

  def internship_location_present
    errors.add(:base, :internship_location_required) unless located?
  end

  def stamp_internship_since
    self.internship_available_since = internship_available? ? Time.current : nil
  end

  def announce_internship
    InternshipAnnouncementJob.perform_later(self)
  end

  def clean_bio
    self.bio = Member.clean_bio(bio)
  end

  def name_parts
    @name_parts ||= begin
      parts = [ user&.first_name.to_s.strip.presence, user&.last_name.to_s.strip.presence ]
      parts.any? ? parts : UserNameBackfill.split(name)
    end
  end

  def first_name_present
    errors.add(:first_name, :blank) if first_name.blank?
  end

  # Le compte de la personne porte les mêmes moitiés : sans ça, l'application
  # (avatars, @mentions, assignés) garderait l'ancien prénom.
  def sync_user_names
    @names_assigned = false
    user&.update!(first_name: first_name, last_name: last_name)
  end

  def email_not_secondary_elsewhere
    return if email.blank? || !will_save_change_to_email?
    if MemberEmail.where(email: email.to_s.strip.downcase).exists?
      errors.add(:email, :secondary_taken)
    end
  end
end
