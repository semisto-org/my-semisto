# 2026-12-09 (Michael) : un bon-cadeau Academy.
#
#   pending ──(paiement reçu)──▶ paid ──(livraison)──▶ delivered
#      └──────────▶ cancelled
#
# L'acheteur·euse choisit un type de bon (`GiftVoucherKind`), une place ou deux
# (duo), une illustration et un mot, et la façon dont le bon part (`delivery`) :
#   • now : au ou à la bénéficiaire, dès le paiement reçu ;
#   • scheduled : au ou à la bénéficiaire, à `deliver_at` (Noël, un
#                 anniversaire…) : `GiftVoucherSweepJob` le fait partir ;
#   • buyer : à l'acheteur·euse, qui le remet en main propre.
#
# Le paiement passe par la page de paiement existante (`/pay/:token`, Stripe
# Checkout) : le bon est le payable d'un `Payment`. Payé, il reçoit son CODE
# D'INSCRIPTION (`PromoCode`, réservé au type d'activité, autant d'utilisations
# que de places), INACTIF tant que le bon n'est pas livré. Livré, il vaut UN AN
# à partir de sa livraison (Michael, 2026-12-09) : le code s'active jusque-là.
#
# Une place réglée par bon est une place PAYÉE (un `Payment` sans Stripe sur
# l'inscription, `GiftVoucher#redeem!`), jamais une réduction : sinon le bilan
# de la session, et la part du formateur·rice Semisto Experience, perdraient
# l'argent que l'acheteur·euse a déjà versé.
class GiftVoucher < ApplicationRecord
  STATUSES = %w[pending paid delivered cancelled].freeze
  DELIVERIES = %w[now scheduled buyer].freeze
  ILLUSTRATIONS = %w[fete anniversaire printemps].freeze
  VALIDITY = 1.year
  # Deux mois avant l'échéance, un rappel si une place reste à prendre.
  REMINDER_BEFORE = 2.months
  CODE_PREFIX = "CADEAU".freeze
  CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789".chars.freeze # ni O/0 ni I/1/L
  REVENUE_CATEGORY = "Bons-cadeaux".freeze

  class Refused < StandardError; end

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :kind, class_name: "GiftVoucherKind", foreign_key: :gift_voucher_kind_id, inverse_of: :gift_vouchers
  # 2026-12-15 : un bon d'une commande entreprise (`GiftVoucherOrder`). Payé par
  # la facture de la commande, il part avec les autres à la personne de contact.
  belongs_to :order, class_name: "GiftVoucherOrder", foreign_key: :gift_voucher_order_id, optional: true, inverse_of: :gift_vouchers
  has_one :promo_code, dependent: :restrict_with_error
  has_many :payments, as: :payable, dependent: :restrict_with_error

  has_secure_token :access_token

  normalizes :buyer_name, :recipient_name, with: ->(v) { v.to_s.squish }
  normalizes :buyer_email, :recipient_email, with: ->(v) { v.to_s.strip.downcase.presence }
  normalizes :message, with: ->(v) { v.to_s.strip }

  validates :status, inclusion: { in: STATUSES }
  validates :delivery, inclusion: { in: DELIVERIES }
  validates :illustration, inclusion: { in: ILLUSTRATIONS }
  validates :places, inclusion: { in: [ 1, 2 ] }
  validates :code, presence: true, uniqueness: true
  validates :unit_price_cents, :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :buyer_name, presence: true, length: { maximum: 120 }
  validates :buyer_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  # Un bon d'entreprise laisse la ligne « Pour » vide, à écrire à la main.
  validates :recipient_name, presence: true, unless: :business?
  validates :recipient_name, length: { maximum: 120 }
  validates :recipient_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, unless: :to_buyer?
  validates :message, length: { maximum: 600 }
  validates :deliver_at, presence: true, if: :scheduled?
  validate :places_offered_by_kind, on: :create
  validate :deliver_at_in_the_future, on: :create

  before_validation(on: :create) { self.code ||= self.class.generate_code }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :due, ->(now = Time.current) { where(status: "paid", delivery: "scheduled").where(deliver_at: ..now) }

  def pending? = status == "pending"
  def paid? = status == "paid"
  def delivered? = status == "delivered"
  def cancelled? = status == "cancelled"
  def scheduled? = delivery == "scheduled"
  def to_buyer? = delivery == "buyer"
  def duo? = places == 2
  def business? = gift_voucher_order_id.present? || order.present?

  # À qui le bon est livré : le ou la bénéficiaire, ou l'acheteur·euse qui le
  # remettra en main propre.
  def holder_email = to_buyer? ? buyer_email : recipient_email
  def holder_name = to_buyer? ? buyer_name : recipient_name

  # Un bon à usage unique, comme un code tapé à la main : `CADEAU-K7MP-Q3XR`.
  def self.generate_code
    loop do
      raw = Array.new(8) { CODE_ALPHABET.sample(random: SecureRandom) }.join
      code = "#{CODE_PREFIX}-#{raw[0, 4]}-#{raw[4, 4]}"
      next if exists?(code: code) || PromoCode.where("LOWER(code) = ?", code.downcase).exists?
      return code
    end
  end

  # La commande publique : le bon naît « en attente », avec le paiement à régler.
  def self.order!(kind:, places:, **attrs)
    raise Refused, I18n.t("gift_vouchers.errors.kind_unavailable") unless kind&.active?

    places = Integer(places.to_s, exception: false) || 1
    transaction do
      voucher = create!(hub: kind.hub, kind: kind, places: places, unit_price_cents: kind.price_for(places) / [ places.to_i, 1 ].max,
                        amount_cents: kind.price_for(places), **attrs)
      voucher.payments.create!(amount_cents: voucher.amount_cents, status: "pending")
      voucher
    end
  end

  def pending_payment = payments.find_by(status: "pending")

  # Le paiement est reçu (`Payment#notify_payable_paid`, webhook Stripe ou
  # encodage manuel) : le code naît, inactif, et le bon part s'il le doit tout
  # de suite. Idempotent : un second paiement ne recrée rien.
  def handle_payment_paid!(payment)
    issued = with_lock do
      next false unless pending?

      update!(status: "paid", paid_at: payment.paid_at || Time.current)
      issue_promo_code!
      true
    end
    return unless issued

    GiftVoucherMailer.purchase_confirmation(self).deliver_later unless to_buyer?
    deliver! unless scheduled?
  end

  # Le bon part. Il vaut un an à partir d'aujourd'hui ; le code s'active
  # jusque-là. Idempotent, et jamais avant d'être payé.
  def deliver!(now: Time.current)
    delivered = with_lock do
      next false unless paid?

      expires = now.to_date + VALIDITY
      update!(status: "delivered", delivered_at: now, expires_on: expires)
      promo_code&.update!(active: true, starts_on: now.to_date, ends_on: expires)
      true
    end
    return unless delivered

    send_delivery_emails
  end

  # The voucher's e-mails leave again (lost, deleted, never arrived): to whoever
  # holds it, and the copy to the buyer. Same code, same expiry date. A business
  # voucher travels with its order, in one e-mail for all of them.
  def resendable? = state == :valid && !business?

  def resend!
    return false unless resendable?

    send_delivery_emails
    true
  end

  # Un bon d'une commande entreprise dont la facture est payée : payé, codé et
  # livré d'un coup (un an de validité dès aujourd'hui), SANS e-mail : la
  # commande envoie tous ses bons ensemble (`GiftVoucherOrder#fulfil!`).
  def issue_for_order!(now: Time.current)
    with_lock do
      next unless pending?

      expires = now.to_date + VALIDITY
      update!(status: "delivered", paid_at: now, delivered_at: now, expires_on: expires)
      issue_promo_code!
      promo_code.update!(active: true, starts_on: now.to_date, ends_on: expires)
    end
  end

  # Le bon ne vaut plus rien : commande abandonnée, ou remboursement décidé par
  # l'équipe. Refusé dès qu'une place a servi.
  def cancel!
    with_lock do
      raise Refused, I18n.t("gift_vouchers.errors.already_used") if uses_count.positive?

      payments.where(status: "pending").update_all(status: "cancelled", updated_at: Time.current)
      promo_code&.update!(active: false)
      update!(status: "cancelled")
    end
  end

  # ── UTILISATION ────────────────────────────────────────────────────────────

  def uses_count = promo_code ? promo_code.uses_count : 0
  def remaining_places = [ places - uses_count, 0 ].max
  def expired?(today = Date.current) = expires_on.present? && expires_on < today
  def used_up? = delivered? && remaining_places.zero?

  # L'état lu d'un coup d'œil sur la liste de l'équipe.
  def state(today = Date.current)
    return :cancelled if cancelled?
    return :pending if pending?
    return :scheduled if paid?
    return :used if used_up?
    return :expired if expired?(today)
    :valid
  end

  # Le bon règle UNE place d'une inscription : un paiement « payé » sans Stripe,
  # du prix de la place, sur l'inscription. Appelé par l'inscription publique,
  # dans sa transaction, après `PromoCode#check!` (sous verrou).
  def redeem!(participant, place_cents)
    return if place_cents.to_i <= 0

    participant.payments.create!(amount_cents: place_cents, status: "paid", kind: "full", paid_at: Time.current,
                                 payment_method: "gift_voucher",
                                 reference: I18n.t("gift_vouchers.payment_reference", code: code))
  end

  # La recette de la vente (Stripe) : HT et TVA au taux du type de bon.
  def revenue_vat_rate = kind.vat_rate

  def description = I18n.t("gift_vouchers.description", kind: kind.name, count: places)

  # Les prochaines dates où le bon peut servir : sessions du type, à venir, non
  # annulées, avec le lien d'inscription quand les inscriptions sont ouvertes.
  UpcomingSession = Data.define(:name, :first_day, :url)

  def upcoming_sessions(limit: 6)
    Project.where(hub_id: hub_id, kind: "academy", is_template: false, training_type_id: kind.training_type_id)
           .reject(&:academy_cancelled?)
           .filter_map do |project|
             day = project.academy_first_day
             next unless day && day >= Date.current

             list = project.training_root&.recordable
             url = Rails.application.routes.url_helpers.public_registration_url(list.registration_token, **ActionMailer::Base.default_url_options) if list.is_a?(ParticipantList) && list.registration_token.present? && list.registration_open?
             UpcomingSession.new(name: project.name, first_day: day, url: url)
           end
           .sort_by(&:first_day)
           .first(limit)
  end

  private

  def send_delivery_emails
    GiftVoucherMailer.delivery(self).deliver_later
    GiftVoucherMailer.delivered_notice(self).deliver_later unless to_buyer?
  end

  def issue_promo_code!
    return if promo_code

    create_promo_code!(
      hub_id: hub_id, code: code, training_type_id: kind.training_type_id,
      label: I18n.t("gift_vouchers.promo_label", kind: kind.name, name: buyer_name),
      discount_kind: "percent", percent_off: 100, max_uses: places, active: false
    )
  end

  def places_offered_by_kind
    errors.add(:places, :inclusion) if kind && !kind.places_offered.include?(places)
  end

  def deliver_at_in_the_future
    errors.add(:deliver_at, :in_the_past, message: I18n.t("gift_vouchers.errors.deliver_at_past")) if scheduled? && deliver_at && deliver_at < 5.minutes.ago
  end
end
