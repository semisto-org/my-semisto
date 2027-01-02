class Payment < ApplicationRecord
  # URL ABSOLUE de la page de paiement (`/pay/:token`) sur l'app principale,
  # PAS sur l'hôte du portail où /pay est capté par le catch-all. Dérivée de
  # l'hôte des e-mails, comme les liens des e-mails.
  def self.page_url(token)
    host = ActionMailer::Base.default_url_options[:host].to_s.presence || "localhost"
    scheme = host.start_with?("localhost") ? "http" : "https"
    port = ActionMailer::Base.default_url_options[:port]
    "#{scheme}://#{host}#{port ? ":#{port}" : ''}/pay/#{token}"
  end

  # `cancelled` : un lien de paiement retiré par la coordination (un encaissement
  # reçu autrement l'a rendu inutile). Il ne se paie plus (`payable?`).
  STATUSES = %w[pending paid refunded cancelled].freeze
  # Ce qu'un encaissement saisi à la main peut poser : jamais `cancelled` ni
  # `refunded`, qui ont chacun leur geste.
  ENTRY_STATUSES = %w[paid pending].freeze
  KINDS = %w[deposit balance full].freeze
  # Modes de paiement proposés au formulaire d'inscription, portés par Stripe Checkout.
  # `transfer` = virement bancaire SEPA via le solde client Stripe (asynchrone : le
  # webhook `checkout.session.async_payment_succeeded` marque le paiement à réception).
  CHECKOUT_METHODS = %w[bancontact card transfer].freeze
  # Paiement en plusieurs fois (2026-12-16) : les modes dont Stripe garde de quoi
  # prélever les mensualités suivantes. Une carte reste une carte ; Bancontact
  # laisse un mandat SEPA sur le compte de la personne.
  SAVABLE_METHODS = %w[bancontact card].freeze
  # How the money came in (2026-12-24), shown as an icon on the registrations
  # list. Written by Checkout (the method chosen there), by the person who
  # records a payment, by the bank reconciliation, the automatic debits and the
  # gift vouchers. Null on older payments: `method_key` then reads what it can.
  PAYMENT_METHODS = (CHECKOUT_METHODS + %w[sepa_debit cash gift_voucher other]).freeze
  # What one can say when recording a payment by hand, in the order of the screen.
  ENTRY_METHODS = %w[transfer cash bancontact other].freeze

  # Epic #355 (P3) — ce que paie ce Payment : l'inscription d'un Participant (Academy)
  # ou une MembershipFee (cotisation ASBL) — ou, le temps d'être réglée, une
  # MembershipApplication (adhésion en autonomie, re-pointée sur sa cotisation au
  # paiement). `participant` reste l'association des
  # chemins d'écriture Academy existants ; `payable` est la référence canonique
  # (backfillée, posée automatiquement à la création).
  belongs_to :participant, optional: true
  belongs_to :payable, polymorphic: true, optional: true
  # Échéancier — l'échéance que ce paiement reçoit, s'il en reçoit une.
  has_one :payment_installment, dependent: :nullify

  before_validation :default_payable_to_participant
  validate :requires_a_payable

  # P4 — INVARIANT MODÈLE : la transition vers `paid` notifie le payable QUEL QUE SOIT
  # le chemin d'écriture. `mark_paid!` (webhook public, marquage manuel) mais AUSSI les
  # chemins qui posent `status: "paid"` directement — encodage admin d'un paiement reçu
  # (PaymentsController#create) et webhook API v1 (find_or_initialize + update!). Même
  # argument que l'invariant P.1 du Participant : posé ici pour couvrir tous les chemins
  # PAR CONSTRUCTION, pas contrôleur par contrôleur.
  after_save :notify_payable_paid, if: -> { saved_change_to_status? && paid? }
  # Compta automatique (décision Michael 2026-07-20) : tout paiement Stripe confirmé
  # écrit sa transaction BRUTE + recette rapprochée sur le compte de trésorerie Stripe
  # (StripeLedger). Même argument d'invariant modèle que P4 — tous les chemins couverts.
  # Ne bloque JAMAIS la confirmation du paiement : la compta se rattrape par backfill.
  after_save :record_in_stripe_ledger, if: -> { saved_change_to_status? && paid? && stripe_payment_intent_id.present? }
  # Échéancier (2026-10-20) — un encaissement, quel que soit son chemin (Stripe,
  # Rapprochement bancaire, encodage à la main), remet l'échéancier de
  # l'inscription d'aplomb : les échéances qu'il couvre cessent de réclamer.
  after_save :resync_payment_plan, if: -> { saved_change_to_status? && paid? && participant_id.present? }
  # Paiement en plusieurs fois (2026-12-16) : chaque mensualité arrivée a son reçu.
  after_save :send_installment_receipt, if: -> { saved_change_to_status? && paid? && participant_id.present? }

  # Jeton non devinable qui adresse la page de paiement publique (`/pay/:token`).
  # Généré à la création ; les paiements existants sont backfillés par la migration.
  has_secure_token :pay_token

  validates :status, inclusion: { in: STATUSES }
  validates :payment_method, inclusion: { in: PAYMENT_METHODS }, allow_nil: true
  # Un encaissement d'inscription a un montant et un genre connus : zéro ou un
  # genre inventé faussaient « reste à payer » et le libellé de la ligne, quel que
  # soit le chemin (écran v1, écran v2, API). Contrôlé à la CRÉATION et pour les
  # paiements d'une inscription seulement : les lignes anciennes (reprise legacy)
  # et les cotisations gardent leurs règles.
  # Sans genre dit, un encaissement d'inscription est « Total », le défaut de tous
  # les chemins v1 (formulaire, API, webhook).
  before_validation(on: :create) { self.kind = "full" if participant_id? && kind.blank? }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }, on: :create, if: :participant_id?
  validates :kind, inclusion: { in: KINDS }, on: :create, if: :participant_id?

  # Rembourser un paiement qui ne l'est pas (pas encaissé, hors Stripe sans `manual`,
  # refus de Stripe) : l'appelant — écran ou API — dit POURQUOI, jamais un 500 muet.
  class NotRefundable < StandardError; end

  # Annuler un lien qui ne s'annule pas : le code dit pourquoi, à l'écran et à l'API.
  # Un lien annulé ne se marque pas payé à la main (`mark_paid!(by_hand: true)`).
  class CancelledPayment < StandardError; end

  class NotCancellable < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(I18n.t("academio.payments.errors.#{code}"))
    end
  end

  def amount_euros = amount_cents.to_i / 100.0
  def paid? = status == "paid"
  def refunded? = status == "refunded"
  def cancelled? = status == "cancelled"
  # Passé par Stripe = un PaymentIntent connu (Checkout, Payment Element, ou préservé
  # à l'import legacy — M4). C'est lui qui rend un remboursement possible d'ici.
  def stripe? = stripe_payment_intent_id.present?

  # The method to show. Payments made before the column existed: through Stripe,
  # the method chosen on the registration form (else simply « online »); by hand,
  # nobody noted it (« other »).
  def method_key
    return payment_method if payment_method.present?
    return "other" unless stripe?

    chosen = participant&.form_data.to_h["payment_method"].to_s
    CHECKOUT_METHODS.include?(chosen) ? chosen : "online"
  end

  # Payable en ligne = en attente, avec un montant strictement positif — et pas
  # pour une inscription annulée (Semisto Experience annulée à J-5, par exemple :
  # sa page de paiement ne doit plus encaisser).
  # Une cotisation (réglée ou demande d'adhésion en attente) ? Décide la catégorie
  # comptable « Cotisations » plutôt que « Formations ».
  def membership? = payable.is_a?(MembershipFee) || payable.is_a?(MembershipApplication)

  # VAT rate of the revenue this payment becomes. A registration is paid VAT
  # included, at the rate of its session (2026-12-25); a session at 0 %, a
  # membership fee or a donation stays "exempt". The hub keeping the books must
  # offer the rate: a revenue it refuses would lose the whole entry.
  def revenue_vat_rate(hub)
    session = participant&.bucket unless membership?
    return "exempt" unless session && session.vat_rate.to_d.positive?

    rate = format("%g", session.vat_rate)
    return rate if hub.vat_rates.include?(rate)

    Rails.logger.warn("[Payment ##{id}] VAT rate #{rate} is not offered by hub #{hub.id}: revenue booked exempt")
    "exempt"
  end

  # The amounts of that revenue: what the person paid is the VAT-included total.
  # `cents`: the total, when the revenue groups several payments of one session.
  def revenue_amounts(hub, cents: amount_cents)
    rate = revenue_vat_rate(hub)
    return { vat_rate: rate, amount_excl_vat_cents: cents } if rate == "exempt"

    { vat_rate: rate, vat_included: true, amount_euros: cents / 100.0 }
  end

  def payable? = status == "pending" && amount_cents.to_i.positive? && participant&.status != "cancelled"

  # Hub du paiement, pour le rapprochement bancaire : cotisation → hub direct ;
  # inscription → hub du bucket du participant. Extrait du contrôleur des
  # transactions (parité interface ↔ API, 2026-10-05) : l'écran et l'API
  # bornent l'encaissement au hub courant par CETTE règle.
  def hub_id_for_reconciliation
    return payable.hub_id if payable.respond_to?(:hub_id) && !payable.is_a?(Participant)
    participant&.bucket&.hub_id
  end

  # Libellé produit affiché sur Stripe Checkout et la page `/pay` — dépend de ce
  # qui est payé. Même registre FR codé que l'existant (« Inscription : … »).
  def description
    case payable
    when MembershipFee
      "Cotisation #{payable.starts_on&.year} · #{payable.hub.name}".strip
    when MembershipApplication, MarketplaceOrder then payable.payment_description
    when GiftVoucher then payable.description
    else
      "Inscription : #{participant&.bucket&.name}".strip
    end
  end

  # Email/nom du payeur, selon le payable.
  def payer_email
    case payable
    when MembershipFee then payable.member_enrollment.member.email.presence
    when MembershipApplication then payable.email.presence
    when MarketplaceOrder then payable.buyer.email.presence
    when GiftVoucher then payable.buyer_email.presence
    else participant&.contact&.email.presence
    end
  end

  def payer_name
    case payable
    when MembershipFee then payable.member_enrollment.member.name.presence
    when MembershipApplication then payable.name.presence
    when MarketplaceOrder then payable.buyer.name.presence
    when GiftVoucher then payable.buyer_name.presence
    else participant&.contact&.civil_name # #1176 (ISC-1104) — pièce comptable : casse civile
    end
  end

  # Crée une session Stripe Checkout (page hébergée) pour ce paiement, avec le mode
  # choisi au formulaire. Renvoie la session (dont `.url` pour rediriger), ou nil si
  # Stripe échoue — l'inscription reste valide, la page de remerciement propose alors
  # le lien de paiement classique.
  #
  # Sous verrou de ligne, relu : une annulation (`cancel!`) au même instant ne
  # laisse jamais une session Checkout neuve sur un lien annulé. Le verrou tient
  # pendant les appels Stripe ; `cancel!`, lui, appelle Stripe hors verrou.
  def start_checkout!(method:, success_url:, cancel_url:)
    return nil unless payable? && CHECKOUT_METHODS.include?(method)

    with_lock { payable? ? open_checkout!(method, success_url, cancel_url) : nil }
  rescue Stripe::StripeError => e
    Rails.logger.error("[Stripe] Checkout Session failed for payment ##{id}: #{e.class} — #{e.message}")
    # Une session refusée ne se voyait que dans les journaux : désormais dans Sentry.
    Rails.error.report(e, handled: true, context: { payment_id: id, method: method })
    nil
  end

  def open_checkout!(method, success_url, cancel_url)
    expire_open_checkout_session!

    params = {
      mode: "payment",
      # API Stripe « endive » (gem stripe 20+, 2026-12-16) : `payment_method_types`
      # n'est plus accepté par Checkout et Stripe refusait TOUTES les sessions
      # (« Le paiement en ligne n'a pas pu démarrer »). Son remplaçant est
      # `allowed_payment_method_types`.
      allowed_payment_method_types: [ method == "transfer" ? "customer_balance" : method ],
      line_items: [ {
        quantity: 1,
        price_data: {
          currency: "eur", unit_amount: amount_cents,
          product_data: { name: description }
        }
      } ],
      customer_email: payer_email,
      success_url: success_url,
      cancel_url: cancel_url,
      metadata: { payment_id: id, participant_id: participant_id }
    }
    if (plan = self_service_plan) && SAVABLE_METHODS.include?(method)
      # Mensualité d'un échéancier en self-service : le même paiement enregistre
      # la carte ou le mandat SEPA pour les prélèvements suivants. Payer une
      # mensualité par ce lien remplace donc le moyen enregistré : c'est aussi
      # comme ça qu'on change de carte.
      params[:customer] = plan.stripe_customer_id.presence || stripe_customer_for(plan)
      params.delete(:customer_email)
      params[:payment_intent_data] = {
        setup_future_usage: "off_session",
        metadata: { payment_id: id, participant_id: participant_id }
      }
    end
    if method == "transfer"
      # Virement SEPA : Stripe génère des coordonnées de virement (IBAN virtuel) et
      # confirme la réception en asynchrone. Contraintes vérifiées en prod (2026-07-13) :
      #   • `customer_balance` exige un Customer EXISTANT (`customer_creation: always`
      #     ne suffit pas → « requires customer to be set ») ;
      #   • `country` = pays de l'IBAN de RÉCEPTION fourni par Stripe — BE n'est pas
      #     proposé (seuls DE/FR/IE/NL) ; FR convient : un virement SEPA belge vers
      #     un IBAN français est un virement ordinaire.
      customer = Stripe::Customer.create(
        email: payer_email,
        name: payer_name,
        metadata: { payment_id: id, participant_id: participant_id }
      )
      params[:customer] = customer.id
      params.delete(:customer_email) # incompatible avec `customer`
      params[:payment_method_options] = {
        customer_balance: {
          funding_type: "bank_transfer",
          bank_transfer: { type: "eu_bank_transfer", eu_bank_transfer: { country: "FR" } }
        }
      }
    end

    session = create_checkout_session(params, method)
    update!(stripe_checkout_session_id: session.id, payment_method: method)
    session
  end
  private :open_checkout!

  # 2027-01-02: saving a Bancontact payment creates a SEPA mandate, and Stripe
  # refuses the whole session when SEPA Direct Debit is not active on the account.
  # Nobody loses their place over that: the installment is then paid by Bancontact
  # without being saved, and the next ones go by payment link (the plan has no
  # saved method, see `PaymentPlan#auto_debit?`). The refusal is still reported.
  def create_checkout_session(params, method)
    Stripe::Checkout::Session.create(params)
  rescue Stripe::InvalidRequestError => e
    saving = params.dig(:payment_intent_data, :setup_future_usage).present?
    raise unless method == "bancontact" && saving && e.message.include?("allowed_payment_method_types")

    Rails.error.report(e, handled: true, context: { payment_id: id, method: method, fallback: "without_saved_method" })
    Stripe::Checkout::Session.create(params.merge(payment_intent_data: params[:payment_intent_data].except(:setup_future_usage)))
  end
  private :create_checkout_session

  # L'échéancier en self-service dont ce paiement porte une mensualité, s'il y en a un.
  def self_service_plan
    plan = payment_installment&.payment_plan
    plan if plan&.self_service?
  end

  def stripe_customer_for(plan)
    customer = Stripe::Customer.create(
      email: payer_email, name: payer_name,
      metadata: { participant_id: participant_id, payment_plan_id: plan.id }
    )
    plan.update!(stripe_customer_id: customer.id)
    customer.id
  end
  private :stripe_customer_for

  # Idempotent : marque le paiement `paid` une seule fois et mémorise l'id du
  # PaymentIntent Stripe. Un second appel (webhook rejoué) est un no-op. La propagation
  # au payable (MembershipFee → email de confirmation P3 ; Participant → adhésion
  # opt-in P4) passe par le callback `notify_payable_paid`, commun à tous les chemins.
  #
  # Sous verrou de ligne, relu : une annulation simultanée (`cancel!`) et cet
  # encaissement se suivent, le second voit l'état laissé par le premier. Le
  # webhook encaisse même un lien annulé (l'argent reçu ne se perd jamais) ;
  # le marquage à la main (`by_hand: true`) le refuse (`CancelledPayment`). Le
  # trop-perçu qui en naît se voit sur l'écran de la session (`overpaid_cents`).
  # Un paiement remboursé ne redevient jamais payé : un webhook rejoué
  # compterait deux fois l'argent déjà rendu.
  #
  # `payment_method` says how the money came in when the caller knows it. Marked
  # by hand without saying so, the method of an earlier Checkout attempt is
  # forgotten: the money did not come through it.
  def mark_paid!(payment_intent_id: nil, by_hand: false, payment_method: nil)
    mark = false
    with_lock do
      raise CancelledPayment if by_hand && cancelled?
      next if paid? || status == "refunded"

      if cancelled?
        Rails.logger.warn("[Paiement] lien annulé ##{id} encaissé malgré tout : trop-perçu à rembourser")
      end

      update!(status: "paid", paid_at: Time.current,
        payment_method: payment_method || (by_hand ? nil : self.payment_method),
        stripe_payment_intent_id: payment_intent_id.presence || stripe_payment_intent_id)
      mark = true
    end
    mark
  end

  # Rembourse le paiement, INTÉGRALEMENT. Passé par Stripe, le remboursement est ÉMIS
  # chez Stripe — l'argent repart vers le moyen de paiement d'origine (carte, Bancontact,
  # ou le compte émetteur d'un virement SEPA) — puis le paiement passe `refunded` et la
  # compta reçoit sa transaction négative (même tag que le webhook `charge.refunded`,
  # qui devient un no-op). Encaissé HORS Stripe (virement direct, encodage manuel),
  # rien ne peut partir d'ici : `manual: true` enregistre un remboursement déjà fait
  # depuis la banque (ou depuis le dashboard Stripe). Irréversible — Stripe ne
  # « dé-rembourse » pas — d'où un GESTE explicite, jamais un statut posé à la main,
  # et une clé d'idempotence : un appel rejoué après une coupure ne rembourse pas deux
  # fois. Seul un paiement encaissé se rembourse.
  #
  # Sous verrou de ligne : deux gestes simultanés (deux onglets, la v1 et l'API)
  # se suivent, et le second relit un paiement déjà `refunded`, donc refusé.
  def refund!(manual: false)
    with_lock do
      raise NotRefundable, I18n.t("academio.payments.errors.not_paid") unless paid?

      if manual
        update!(status: "refunded", refunded_at: Time.current)
      elsif stripe?
        refund = Stripe::Refund.create(
          { payment_intent: stripe_payment_intent_id, metadata: { payment_id: id } },
          { idempotency_key: "payment-#{id}-refund" }
        )
        update!(status: "refunded", refunded_at: Time.current, stripe_refund_id: refund.id)
        record_refund_in_stripe_ledger(refund)
      else
        raise NotRefundable, I18n.t("academio.payments.errors.no_stripe")
      end
    end
    self
  rescue Stripe::StripeError => e
    # Le message brut de Stripe reste dans le journal : il peut nommer la carte ou
    # le compte, et il est en anglais. La personne lit un refus générique.
    Rails.logger.error("[Stripe] Refund failed for payment ##{id}: #{e.class} — #{e.message}")
    raise NotRefundable, I18n.t("academio.payments.errors.stripe")
  end

  # Annuler un lien de paiement encore ouvert, quand l'argent est arrivé
  # autrement (virement direct, liquide encodé à la main). Le paiement passe
  # `cancelled` : sa page publique et Stripe Checkout le refusent (`payable?`).
  # Refusé, avec un code :
  # - `not_pending` : seul un paiement en attente s'annule ;
  # - `installment_payment` : il porte une échéance, qui se gère dans l'échéancier ;
  # - `transfer_in_flight` : la personne a déjà validé un virement chez Stripe, les
  #   fonds peuvent arriver dans les jours qui viennent (cf.
  #   `expire_open_checkout_session!`) ; l'annuler perdrait ce virement ;
  # - `stripe_unreachable` : Stripe ne répond pas, on ne sait pas si la session
  #   est encore ouverte.
  # Un virement qui arrive malgré tout reste encaissé par le webhook
  # (`mark_paid!`) : de l'argent reçu ne se perd jamais.
  #
  # Stripe est appelé HORS verrou (on ne tient pas la ligne pendant un appel
  # réseau), puis tout se relit SOUS verrou : un encaissement arrivé entre-temps
  # (webhook, marquage à la main) donne `not_pending`, jamais un paiement payé
  # réécrit en annulé ; une session Checkout ouverte entre-temps par la personne
  # donne `checkout_in_progress`, jamais une session vivante sur un lien annulé.
  def cancel!
    raise NotCancellable, :not_pending unless status == "pending"
    raise NotCancellable, :installment_payment if payment_installment

    closed_session = stripe_checkout_session_id
    close_checkout_session_for_cancel!
    with_lock do
      raise NotCancellable, :not_pending unless status == "pending"
      raise NotCancellable, :checkout_in_progress if stripe_checkout_session_id != closed_session

      update!(status: "cancelled")
    end
    self
  end

  private

  # La transaction négative « à rapprocher » du remboursement — écrite ICI, sans attendre
  # le webhook, avec le tag qu'il poserait (`[stripe-refund:<charge>]`) : les deux chemins
  # se neutralisent, aucun doublon. Ne bloque jamais le remboursement (l'argent est parti).
  #
  # Dans son PROPRE point de sauvegarde : `refund!` l'appelle sous `with_lock` (et
  # l'API sous `Payment.transaction { lock! }`). Une erreur SQL ici (la création
  # concurrente du compte « Stripe », par exemple) avorte la transaction PostgreSQL ;
  # sans savepoint, le `rescue` ci-dessous l'avalerait et Rails changerait le COMMIT
  # en ROLLBACK silencieux : remboursement parti chez Stripe, paiement resté `paid`.
  # Le savepoint annule l'écriture comptable seule, le paiement passe `refunded`.
  def record_refund_in_stripe_ledger(refund)
    Payment.transaction(requires_new: true) do
      StripeLedger.record_refund!(
        charge_id: refund.charge, amount_cents: refund.amount.to_i,
        date: Date.current, description: description
      )
    end
  rescue StandardError => e
    Rails.logger.error("[StripeLedger] échec d'enregistrement du remboursement #{id}: #{e.class} #{e.message}")
  end

  # #704 — changer de moyen de paiement crée une NOUVELLE session Checkout ; sans
  # ce ménage, la précédente reste vivante et deux pages de paiement répondent
  # pour la même inscription. On n'expire que les sessions `open` (jamais
  # abouties). Une session `complete` en attente de virement n'est JAMAIS touchée :
  # les instructions sont déjà parties chez la personne et les fonds peuvent
  # arriver des jours plus tard — l'invalider en silence perdrait le virement.
  # Ne bloque jamais le paiement : au pire on laisse une session orpheline, ce
  # que Stripe expire de lui-même après 24 h.
  def expire_open_checkout_session!
    return if stripe_checkout_session_id.blank?

    previous = Stripe::Checkout::Session.retrieve(stripe_checkout_session_id)
    Stripe::Checkout::Session.expire(stripe_checkout_session_id) if previous.status == "open"
  rescue StandardError => e
    Rails.logger.warn("[Stripe] expiration de la session #{stripe_checkout_session_id} impossible : #{e.class} — #{e.message}")
  end

  def close_checkout_session_for_cancel!
    return if stripe_checkout_session_id.blank?

    session = Stripe::Checkout::Session.retrieve(stripe_checkout_session_id)
    raise NotCancellable, :transfer_in_flight if session.status == "complete"

    Stripe::Checkout::Session.expire(stripe_checkout_session_id) if session.status == "open"
  rescue Stripe::StripeError
    raise NotCancellable, :stripe_unreachable
  end

  def notify_payable_paid
    payable.handle_payment_paid!(self) if payable.respond_to?(:handle_payment_paid!)
  end

  def resync_payment_plan
    PaymentPlan.find_by(participant_id: participant_id)&.resync_pending_payments!
  end

  # La première mensualité est dans la confirmation d'inscription ; les
  # suivantes reçoivent un court reçu, une fois (journal par échéance).
  def send_installment_receipt
    installment = payment_installment
    plan = installment&.payment_plan
    return unless plan&.self_service? && installment.due_on.present?
    return if plan.payment_installments.find(&:due_on)&.id == installment.id

    person = plan.participant
    return if person.contact&.email.blank? || person.status == "cancelled"
    return unless AcademyEmailDelivery.record_once!(participant: person, kind: "installment_receipt", payment_installment: installment)

    AcademyMailer.installment_receipt(installment).deliver_later
  end

  def record_in_stripe_ledger
    StripeLedger.record_payment!(self)
  rescue StandardError => e
    Rails.logger.error("[StripeLedger] échec d'enregistrement du paiement #{id}: #{e.class} #{e.message}")
  end

  # Back-compat : les chemins Academy créent toujours `participant.payments.create!` —
  # le payable canonique est posé automatiquement.
  def default_payable_to_participant
    self.payable ||= participant
  end

  def requires_a_payable
    errors.add(:payable, :blank) if payable.blank?
  end
end
