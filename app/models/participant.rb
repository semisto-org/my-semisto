class Participant < ApplicationRecord
  include Recordable
  has_rich_text :internal_note

  STATUSES = %w[registered confirmed waitlist cancelled].freeze
  SOURCES = %w[manual form].freeze
  # Covoiturage (parité legacy) : propose une place, en cherche une, ou n'est pas concerné.
  CARPOOLINGS = %w[none offering seeking].freeze
  # inc. 5 — les champs d'une inscription que l'écran d'édition et l'API laissent
  # écrire. La catégorie est à part : elle se résout par un recording VISIBLE,
  # jamais par un identifiant nu.
  EDITABLE_ATTRIBUTES = %i[status carpooling departure_city departure_postal_code
                           departure_country photo_consent internal_note].freeze

  belongs_to :contact
  belongs_to :participant_category, optional: true
  # Academy (2026-10-07) — le code promo saisi à l'inscription, et la réduction
  # CALCULÉE à ce moment-là (`discount_cents`). Figée : changer le code demain ne
  # réécrit pas ce que la personne doit.
  belongs_to :promo_code, optional: true
  has_many :payments, dependent: :destroy
  has_one :payment_plan, dependent: :destroy
  # Semisto Experience — l'adresse relais de cette inscription (messagerie formateur).
  has_many :experience_relays, dependent: :destroy
  # 2026-10-24 — les emails écrits aux participant·es : reçus, ou décochée à l'envoi.
  has_many :training_message_recipients, dependent: :delete_all
  # Purge de la corbeille (Sentry TERRANOVA-2026-17) : le journal d'envoi et les
  # présences n'ont pas de sens sans l'inscription. Une cotisation, elle, reste à
  # son membre et perd seulement le lien.
  has_many :academy_email_deliveries, dependent: :delete_all
  has_many :attendances, dependent: :delete_all
  has_many :membership_fees, dependent: :nullify
  # Phase 6b.2 — packs sélectionnés par le participant à son inscription (recettes).
  has_many :registration_packs, dependent: :destroy
  has_many :training_packs, through: :registration_packs

  # #1076 — L'ACCOMPAGNANT·E D'UN PACK. Sa place est payée par le pack de la
  # personne principale : iel n'a ni `registration_pack` ni `Payment`. Le lien
  # vivait dans `form_data["companion_of"]` (un e-mail — donc un lien qui casse
  # dès qu'on corrige une adresse) ; il est désormais porté par le modèle.
  belongs_to :companion_of_participant, class_name: "Participant", optional: true
  has_many :pack_companions, class_name: "Participant",
           foreign_key: :companion_of_participant_id, inverse_of: :companion_of_participant,
           dependent: :nullify

  # Une inscription qui a une HISTOIRE : de l'argent reçu ou rendu, une
  # transaction chez Stripe, ou une présence notée. La purge automatique ne la
  # prend jamais (`Recording#purge_kept_reason`) : la détruire emporterait ses
  # `Payment`.
  scope :with_history, -> {
    where(id: Payment.where(status: %w[paid refunded]).or(Payment.where.not(stripe_payment_intent_id: nil))
                     .where.not(participant_id: nil).select(:participant_id))
      .or(where(id: Attendance.where(present: true).select(:participant_id)))
  }
  # « Comment as-tu connu cette formation ? » : nil quand la question n'a pas été
  # posée, sinon les libellés cochés, « Autre » suivi de sa précision.
  def referral_labels
    referral_channels&.map do |key|
      label = ReferralChannel.label(key)
      key == ReferralChannel::OTHER && referral_other.present? ? "#{label} : #{referral_other}" : label
    end
  end

  def purgeable? = !self.class.with_history.exists?(id)

  def paid_cents = payments.where(status: "paid").sum(:amount_cents)
  def pending_cents = payments.where(status: "pending").sum(:amount_cents)

  # #1076 — LE SIÈGE D'UN PACK EST PAYÉ PAR LE PACK, JAMAIS PAR LA CATÉGORIE.
  #
  # Dû = tarif de la catégorie + sous-totaux des packs sélectionnés — SAUF quand la
  # place de cette personne est déjà comprise dans un pack (`pack_seat`). C'était le
  # défaut : l'inscription publique donne à l'inscrit·e principal·e d'un pack la
  # catégorie du PREMIER SIÈGE du pack (`main_category = @category || pack_seats.shift`),
  # si bien qu'un duo à 1 700 € payé en entier réclamait encore 980 € — le prix du
  # siège, facturé une seconde fois. Un pack ajouté à la main par la coordination
  # (`Academio::PacksController#add_selection`) reste ADDITIF : il ne pose pas
  # `pack_seat`, et il s'ajoute donc bien au tarif individuel.
  #
  # L'accompagnant·e porte `pack_seat` sans aucun pack à elle/lui : son dû tombe
  # naturellement à zéro, et sa place cesse d'être réclamée deux fois.
  #
  # Un code promo retire sa réduction (`discount_cents`), jamais en dessous de zéro.
  #
  # 2026-10-21 — UNE ACTIVITÉ ANNULÉE N'ATTEND RIEN. Les cinq inscrit·es du cursus
  # 2026-2027, annulé et leurs acomptes remboursés, « devaient » encore 3 600 €
  # chacun·e dans Personnes, Argent et l'API. Le dû tombe à zéro ici, une fois :
  # tout ce qui lit `expected_cents` (relances, liens de paiement, bandeaux) suit.
  def expected_cents
    return 0 if activity_cancelled?

    tariff_cents
  end

  # Le prix de la place, annulation de l'activité ignorée — ce qui décide si la
  # place est gratuite (`seat_taken?`), pas ce que la personne doit.
  def tariff_cents
    [ gross_expected_cents - discount_cents.to_i, 0 ].max
  end

  # La session de cette inscription est annulée (`Project#academy_cancelled?`).
  def activity_cancelled? = bucket&.academy_cancelled? || false

  # Le dû AVANT code promo — ce qu'affiche « au lieu de … ».
  def gross_expected_cents
    packs_cents = registration_packs.sum(&:subtotal_cents)
    return packs_cents if pack_seat?

    participant_category&.price_cents.to_i + packs_cents
  end

  def discounted? = promo_code_id.present? && discount_cents.to_i.positive?

  # La place de cette personne est payée par le pack de QUELQU'UN D'AUTRE.
  def covered_by_pack? = companion_of_participant_id.present?

  # ── UNE PLACE EST PRISE QUAND L'ACOMPTE EST REÇU (#1077) ───────────────────
  #
  # Le formulaire public crée l'inscription AVANT le paiement : le participant naît
  # « registered », un `Payment` en attente est posé, puis la personne part chez
  # Stripe. Si elle ferme la page — ou choisit le virement et ne vire jamais —
  # l'inscription reste telle quelle, indéfiniment, et sa place reste bloquée. Valère
  # Svensson tenait ainsi une place depuis six semaines sur une session Stripe
  # « Incomplete ». Une place n'est donc PRISE que quand de l'argent est arrivé ; les
  # inscriptions sans acompte se comptent à part, elles ne disparaissent pas.
  #
  # Le corollaire : ce qui ne coûte rien est pris d'office — une inscription gratuite,
  # et l'accompagnant·e d'un pack (#1076), dont la place EST payée, par l'autre.
  def deposit_received? = paid_cents.positive?
  def alive? = status != "cancelled"
  def seat_taken? = alive? && (deposit_received? || tariff_cents.zero?)
  def awaiting_deposit? = alive? && !deposit_received? && expected_cents.positive?

  # RÉSERVATION COURTE : entre la soumission du formulaire et le retour de Stripe, la
  # place doit rester tenue — sinon on la refuserait à quelqu'un qui est en train de
  # payer. Vingt-quatre heures, parce qu'un virement bancaire lancé le soir n'arrive
  # pas dans l'heure. Passé ce délai, la place est rendue.
  DEPOSIT_HOLD = 24.hours
  def seat_held?(now = Time.current) = awaiting_deposit? && created_at.present? && created_at > now - DEPOSIT_HOLD

  # Depuis combien de jours cet acompte se fait attendre — l'âge du plus ANCIEN
  # paiement en attente (le premier réclamé), sinon celui de l'inscription.
  def awaiting_deposit_days(now = Time.current)
    oldest = payments.select { |pmt| pmt.status == "pending" }.filter_map(&:created_at).min
    reference = oldest || created_at
    return 0 if reference.blank?

    ((now - reference) / 1.day).floor
  end

  # 2026-10-21 — UNE INSCRIPTION À TRAITER. Rien reçu depuis un mois : ce n'est
  # plus une relance de routine, c'est une décision (dernière relance ou
  # annulation). Le bureau des inscriptions la sort de la liste du quotidien
  # pour la poser dans « À traiter » — elle ne s'y noie plus entre les soldés.
  STALE_DEPOSIT_DAYS = 30
  def stale_deposit?(now = Time.current) = awaiting_deposit? && awaiting_deposit_days(now) >= STALE_DEPOSIT_DAYS

  # Le nom de la personne dont le pack couvre cette place — pour le dire à l'écran
  # (« Couvert par le pack de Patricia Fischbach »), jamais un identifiant nu.
  #
  # #1176 (ISC-1104) : casse CIVILE. Ce nom part aussi dans la confirmation
  # d'inscription (`AcademyMailer#registration_confirmation`), et une phrase en
  # prose qui crie un nom de famille se lit mal des deux côtés.
  def pack_payer_name = companion_of_participant&.contact&.nom_civil

  # Lieu de départ formaté (coordination covoiturage).
  def departure = [ departure_postal_code, departure_city, departure_country ].map(&:presence).compact.join(" ")
  def carpooling? = carpooling.present? && carpooling != "none"

  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }
  validates :carpooling, inclusion: { in: CARPOOLINGS }, allow_blank: true
  validates :discount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :companion_link_is_sound
  validate :category_of_the_same_activity

  # #1076 — INVARIANT MODÈLE : être accompagnant·e, c'est avoir sa place dans un
  # pack. Le drapeau n'est donc jamais à poser à la main en plus du lien — un
  # contrôleur qui l'oublierait rendrait la personne impayée à nouveau.
  before_validation { self.pack_seat = true if companion_of_participant_id.present? }

  # Epic #355 P6 (critère verrouillé Michael 2026-07-14) — l'ancien invariant P.1
  # (« participer ouvre My Semisto », after_create grant_portal_access_to_member)
  # est SUPPRIMÉ, remplacé par l'adhésion opt-in au 1er paiement (P4, ci-dessous) :
  # un participant opt-out non-membre n'a PAS accès à My Semisto.

  # Epic #355 (P4) — INVARIANT MODÈLE : au 1ER paiement confirmé de ce participant,
  # si la personne a coché « je deviens membre » à l'inscription (`membership_opt_in`)
  # et n'est pas encore membre du hub, l'adhésion adhérent est créée : cotisation
  # `offered_activity` payée 1 € (réputée prélevée hors TVA sur l'inscription), période
  # 1 an à partir de la date du paiement, liée au participant. Appelé par le callback
  # `Payment#notify_payable_paid` — couvre webhook Stripe public, webhook API v1 et
  # encodage manuel d'un paiement, PAR CONSTRUCTION. Aucune adhésion silencieuse :
  # l'email de bienvenue « via ton inscription » part avec la création. Idempotent :
  # un 2e paiement (solde) ou un membre existant ne déclenchent rien.
  def handle_payment_paid!(payment)
    deliver_held_confirmation!
    return unless membership_opt_in?
    return if payments.where(status: "paid").where.not(id: payment.id).exists? # 1er paiement seulement
    email = contact&.email
    return if email.blank? || contact.hub.nil?

    hub = contact.hub
    member = Member.for_email!(email, name: contact.display_name)
    return if member.member_enrollments.exists?(hub: hub) # déjà membre → rien

    paid_at = payment.paid_at || Time.current
    enrollment = nil
    transaction do
      # P6 : plus d'enable_portal! — l'adhésion créée ci-dessous EST le gate My Semisto.
      contact.update!(member: member) if contact.member_id.nil?
      enrollment = hub.member_enrollments.create!(member: member, membership_type: "adherent", joined_on: paid_at.to_date)
      enrollment.membership_fees.create!(
        hub: hub, source: "offered_activity", status: "paid", paid_at: paid_at,
        starts_on: paid_at.to_date, ends_on: paid_at.to_date + 1.year - 1.day,
        amount_cents: 100, participant: self
      )
    end
    MembershipMailer.academy_welcome(enrollment, self).deliver_later
  end

  # LA CONFIRMATION D'INSCRIPTION ATTEND LE PAIEMENT EN LIGNE (2026-12-24). Partie à
  # la soumission du formulaire, elle disait « Reste à régler » à des personnes qui
  # payaient par carte dans la minute. Elle part désormais dès l'encaissement ; sans
  # paiement après ce délai, `RegistrationConfirmationJob` l'envoie avec le lien.
  CONFIRMATION_HOLD = 30.minutes

  # Au plus une fois par inscription, si le type d'activité l'active. L'envoi attend
  # le commit : l'e-mail se rédige à l'envoi et doit lire le paiement déjà encaissé.
  def deliver_confirmation_once!
    return false if bucket.nil? || contact&.email.blank? || !alive?
    return false unless AcademyLifecycleEmailsJob.type_allows?(bucket.training_type, "confirmation")
    return false unless AcademyEmailDelivery.record_once!(participant: self, kind: "confirmation")

    ActiveRecord.after_all_transactions_commit { AcademyMailer.registration_confirmation(self).deliver_later }
    true
  end

  # Seulement une inscription du formulaire toute récente : un solde encaissé des mois
  # plus tard, ou une inscription encodée à la main, ne déclenche pas de confirmation.
  def deliver_held_confirmation!
    deliver_confirmation_once! if source == "form" && created_at > 1.day.ago
  end

  # ── LES GESTES DE LA COORDINATION SUR UNE INSCRIPTION ──────────────────────
  #
  # Ils vivaient dans `ParticipantsController` ; ils sont ici pour que l'écran et
  # l'API les appellent à l'identique (parité interface ↔ API, 2026-10-05).

  # Inscription MANUELLE dans une formation (la ParticipantList `list`). La
  # personne est retrouvée dans le hub par e-mail, casse ignorée, ou créée ; ses
  # nom et prénom sont ceux saisis. Rend le Recording du participant. Lève
  # RecordInvalid sur l'invariant de spine (#704 — doublon d'inscription).
  def self.register_manually!(list:, creator:, first_name:, last_name:, email:, category: nil, status: nil)
    transaction do
      contact = person_for_registration(list.bucket.hub, email)
      contact.assign_attributes(kind: "person", first_name: first_name, last_name: last_name)
      contact.save!

      recording = Recording.compose!(
        bucket: list.bucket, creator: creator, parent: list,
        recordable: new(contact: contact, participant_category: category,
                        status: status.presence || "registered", source: "manual").tap { |pa| pa.activity_for_validation = list.bucket_id },
        title: contact.display_name
      )
      recording.record_event!(actor: creator, action: "registered")
      recording
    end
  end

  # #1016 — retrouver la personne du hub par e-mail, SANS tenir compte de la casse.
  # L'invariant modèle `Contact#email_free_in_hub` compare lui aussi en minuscules :
  # sans ça, inscrire « Jean@X.be » quand « jean@x.be » existe déjà buterait sur le
  # refus de doublon au lieu de retrouver la personne. Sans e-mail, chaque
  # inscription manuelle crée bien un contact neuf (rien à dédoublonner).
  def self.person_for_registration(hub, email)
    normalized = email.to_s.strip.downcase
    return hub.contacts.people.new if normalized.blank?

    Contact.personne_par_email(hub, normalized) || # 2026-10-21 — et les adresses secondaires
      hub.contacts.people.new(email: normalized)
  end
  private_class_method :person_for_registration

  # Un lien de paiement de plus ferait payer deux fois : le « dû moins payé » ne
  # compte pas l'attente, si bien que deux liens ouverts (deux onglets, un appel
  # d'API) ou un lien à côté des échéances d'un échéancier s'encaissent tous les
  # deux. Le refus porte un code nommé, que l'écran et l'API disent tels quels.
  class BalancePaymentRefused < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(I18n.t("academio.payments.errors.#{code}"))
    end
  end

  # Ce qui empêche d'ouvrir un nouveau lien de paiement, ou nil.
  # - un échéancier : ses échéances portent déjà leurs paiements en attente ;
  # - un paiement en attente encore payable : son lien est déjà ouvert.
  def balance_payment_blocker
    return :payment_plan_exists if payment_plan
    return :pending_payment_exists if payments.any? { |pmt| pmt.payable? }

    nil
  end

  # Paylink — un Payment en attente pour le montant restant dû (dû − déjà payé),
  # dont on enverra ou copiera le lien. nil quand rien n'est dû ; refusé
  # (`BalancePaymentRefused`) quand un lien ou un échéancier existe déjà. Le verrou
  # sur l'inscription sérialise deux clics simultanés.
  def create_balance_payment!
    with_lock do
      payments.reset
      outstanding = expected_cents - paid_cents
      next nil unless outstanding.positive?

      blocker = balance_payment_blocker
      raise BalancePaymentRefused, blocker if blocker

      payments.create!(amount_cents: outstanding, status: "pending", kind: "balance")
    end
  end

  # Paylink — envoie par e-mail au contact le lien du Payment en attente le plus
  # récent. Rend ce paiement, ou nil s'il n'y a rien de payable ou pas d'e-mail.
  #
  # #1018 — CE QUI PART DOIT S'ÉCRIRE : ligne MANUELLE au journal (deux relances
  # le même jour sont deux faits distincts). #1170 — LA TRACE D'ABORD, l'envoi
  # ensuite : la trace traverse la garde d'écriture du projet, et un e-mail parti
  # ne se reprend pas.
  def send_payment_link!
    payment = payments.where(status: "pending").order(:created_at).last
    return nil unless payment&.payable? && contact&.email.present?

    AcademyEmailDelivery.record_manual!(participant: self, kind: "payment_link")
    AcademyMailer.payment_link(payment).deliver_later
    payment
  end

  # #1077 — RELANCER L'ACOMPTE, tout de suite. Le job le fait à J+7 et J+21 ; ce
  # geste-ci sert le cas où la coordination sait quelque chose que le calendrier
  # ignore. Même e-mail, même journal ; idempotence JOURNALIÈRE. Rend
  # :sent, :nothing_to_remind ou :already_today.
  def remind_deposit!
    payment = payments.select { |pmt| pmt.status == "pending" && pmt.payable? }.min_by(&:created_at)
    return :nothing_to_remind if !awaiting_deposit? || payment.nil? || contact&.email.blank?
    return :already_today unless AcademyEmailDelivery.record_once_today!(participant: self, kind: "deposit_reminder")

    AcademyMailer.deposit_reminder(payment).deliver_later
    :sent
  end

  # #1018 (ISC-857) — RENVOYER LA CONFIRMATION D'INSCRIPTION, telle quelle, avec
  # une ligne MANUELLE au journal : l'idempotence de la confirmation automatique
  # n'est ni consommée ni rendue. La trace d'abord (#1170, cf. ci-dessus). Rend
  # false quand le contact n'a pas d'e-mail.
  def resend_confirmation!
    return false if contact&.email.blank?

    AcademyEmailDelivery.record_manual!(participant: self, kind: "confirmation")
    AcademyMailer.registration_confirmation(self).deliver_later
    true
  end

  # À la création, l'inscription n'a pas encore de recording : la validation du
  # tarif lit l'activité visée ici (`register_manually!` la pose).
  attr_writer :activity_for_validation

  private

  # Le tarif d'une inscription est un tarif de SA session : un id de tarif d'une
  # autre formation (même ouvrable par la personne) ferait payer le prix d'une
  # autre session et afficherait son libellé ici. Gardé au MODÈLE, pour l'écran
  # v1, l'écran v2 et l'API ensemble ; contrôlé seulement quand le tarif change,
  # pour ne pas bloquer la mise à jour d'une inscription ancienne.
  def category_of_the_same_activity
    return if participant_category.nil?
    return if persisted? && !will_save_change_to_participant_category_id?

    mine = recording&.bucket_id || @activity_for_validation
    theirs = participant_category.recording&.bucket_id
    return if mine.blank? || theirs.blank? || mine == theirs

    errors.add(:participant_category, :other_activity,
      message: I18n.t("errors.participant.category_other_activity", default: "n'est pas un tarif de cette session"))
  end

  # #1076 — le lien accompagnant·e ne peut pointer ni sur soi-même, ni sur une
  # inscription d'une AUTRE activité : ce serait une place payée par un pack qui
  # n'existe pas ici, et une fuite de nom d'un projet à l'autre sur l'écran.
  # Gardé au MODÈLE, comme `RegistrationPack#pack_on_same_activity_as_participant` :
  # l'API polymorphe écrit des participants sans passer par le formulaire public.
  def companion_link_is_sound
    return if companion_of_participant_id.blank?

    if companion_of_participant_id == id
      errors.add(:companion_of_participant, :itself,
        message: I18n.t("errors.participant.companion_itself", default: "ne peut pas être la personne elle-même"))
      return
    end

    mine  = recording&.bucket_id
    theirs = companion_of_participant&.recording&.bucket_id
    return if mine.blank? || theirs.blank? || mine == theirs

    errors.add(:companion_of_participant, :other_activity,
      message: I18n.t("errors.participant.companion_other_activity", default: "n'est pas inscrit·e à la même activité"))
  end
end
