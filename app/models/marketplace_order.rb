# 2026-10-29 — UN ÉCHANGE SUR LA MARKETPLACE DES MEMBRES (Michael).
#
#   requested → accepted → received
#            ↘ refused   ↘ cancelled
#
# L'acheteur demande (une quantité, ou les dates d'une location, et un mot au
# vendeur). Une location compte ses journées du premier au dernier jour inclus ;
# deux locations acceptées d'un même outil ne se chevauchent jamais (vérifié à
# la demande, et de nouveau, sous verrou, à l'acceptation). Le vendeur ACCEPTE d'abord (décision du 2026-10-29) : c'est
# là que le stock est réservé ; ou il refuse, avec un mot. La remise se fait
# entre eux, puis l'acheteur confirme « Reçu » :
#   - en Semos, le transfert part à ce moment-là (`Semos::Transfer`, #1562) ;
#   - en don, l'acheteur paie son don à SEMISTO en ligne (Stripe Checkout,
#     `Payment` dont l'échange est le payable) ; le paiement confirmé clôt
#     l'échange (`handle_payment_paid!`).
# Avant « Reçu », l'un ou l'autre peut annuler : le stock réservé revient.
class MarketplaceOrder < ApplicationRecord
  STATUSES = %w[requested accepted refused received cancelled].freeze
  PAYMENT_KINDS = %w[semos donation].freeze
  OPEN_STATUSES = %w[requested accepted].freeze
  MAX_QUANTITY = 99
  REVENUE_CATEGORY = "Dons"

  # `field` : le champ du formulaire « Je prends » en cause (quantité ou dates),
  # pour que l'écran dise le refus à côté de lui.
  class Refused < StandardError
    attr_reader :field

    def initialize(message = nil, field: nil)
      super(message)
      @field = field
    end
  end

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :listing, class_name: "MarketplaceListing", foreign_key: :marketplace_listing_id, inverse_of: :orders
  belongs_to :buyer, class_name: "Member"
  belongs_to :seller, class_name: "Member"
  belongs_to :cancelled_by, class_name: "Member", optional: true
  belongs_to :semos_entry, optional: true
  has_many :payments, as: :payable, dependent: :restrict_with_error

  normalizes :message, :seller_note, with: ->(v) { v.to_s.strip.presence }

  validates :status, inclusion: { in: STATUSES }
  validates :payment_kind, inclusion: { in: PAYMENT_KINDS }
  validates :quantity, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_QUANTITY }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :message, :seller_note, length: { maximum: 2000 }
  validates :starts_on, :ends_on, presence: true, if: -> { listing&.rental? }

  scope :open, -> { where(status: OPEN_STATUSES) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :involving, ->(member) { where(buyer: member).or(where(seller: member)) }
  # Les locations qui tiennent l'outil : acceptées, ou reçues et pas finies.
  scope :holding_dates, -> { where(status: %w[accepted received]).where.not(starts_on: nil) }
  scope :overlapping, ->(from, to) { where("starts_on <= ? AND ends_on >= ?", to, from) }

  def requested? = status == "requested"
  def accepted? = status == "accepted"
  def received? = status == "received"
  def open? = OPEN_STATUSES.include?(status)
  def semos? = payment_kind == "semos"
  def donation? = payment_kind == "donation"
  def buyer?(member) = member.present? && buyer_id == member.id
  def seller?(member) = member.present? && seller_id == member.id
  def pending_payment = payments.find_by(status: "pending")
  def rental_period? = starts_on.present? && ends_on.present?

  class << self
    # La demande de l'acheteur. Refuse une annonce hors ligne, la sienne, un mode
    # de paiement que l'annonce ne propose pas, ou plus que le stock.
    def request!(listing:, buyer:, quantity: 1, payment_kind: nil, message: nil, starts_on: nil, ends_on: nil)
      raise Refused, I18n.t("marketplace.orders.errors.not_available") unless listing.published?
      raise Refused, I18n.t("marketplace.orders.errors.own_listing") if listing.authored_by?(buyer)
      if listing.rental?
        starts_on, ends_on = rental_period!(starts_on, ends_on)
        check_dates!(listing, starts_on, ends_on)
        quantity = (ends_on - starts_on).to_i + 1
      else
        starts_on = ends_on = nil
        quantity = Integer(quantity.to_s, exception: false)
        raise Refused.new(I18n.t("marketplace.orders.errors.quantity"), field: "quantity") unless quantity&.between?(1, MAX_QUANTITY)
      end
      kind = payment_kind.to_s.presence || (listing.price_semos_cents ? "semos" : "donation")
      unit = kind == "semos" ? listing.price_semos_cents : (listing.donation_cents if kind == "donation")
      raise Refused, I18n.t("marketplace.orders.errors.payment_kind") unless unit
      check_stock!(listing, quantity)

      order = create!(hub: listing.hub, listing: listing, buyer: buyer, seller: listing.member, quantity: quantity,
                      payment_kind: kind, amount_cents: unit * quantity, message: message,
                      starts_on: starts_on, ends_on: ends_on)
      MarketplaceMailer.order_event(order, "requested").deliver_later
      order
    end

    # Les dates d'une location : lisibles, pas dans le passé, dans l'ordre, et
    # pas plus de MAX_QUANTITY journées.
    def rental_period!(starts_on, ends_on)
      from = parse_date(starts_on)
      to = parse_date(ends_on) || from
      raise Refused.new(I18n.t("marketplace.orders.errors.dates_missing"), field: "dates") unless from && to
      raise Refused.new(I18n.t("marketplace.orders.errors.dates_past"), field: "dates") if from < Date.current
      raise Refused.new(I18n.t("marketplace.orders.errors.dates_order"), field: "dates") if to < from
      raise Refused.new(I18n.t("marketplace.orders.errors.dates_too_long", count: MAX_QUANTITY), field: "dates") if (to - from).to_i + 1 > MAX_QUANTITY
      [ from, to ]
    end

    # L'outil est-il libre sur toute la période ? `except` écarte l'échange
    # qu'on est en train d'accepter.
    def check_dates!(listing, from, to, except: nil)
      taken = listing.orders.holding_dates.overlapping(from, to)
      taken = taken.where.not(id: except.id) if except
      clash = taken.order(:starts_on).first
      return unless clash
      raise Refused.new(I18n.t("marketplace.orders.errors.dates_taken",
                               from: I18n.l(clash.starts_on, format: :long), to: I18n.l(clash.ends_on, format: :long)), field: "dates")
    end

    def parse_date(value)
      return value if value.is_a?(Date)
      Date.iso8601(value.to_s.strip)
    rescue Date::Error
      nil
    end

    # Une location rend l'outil : elle ne touche pas au stock, ce sont ses
    # dates qui le tiennent.
    def check_stock!(listing, quantity)
      return if listing.rental? || listing.stock.nil? || quantity <= listing.stock
      message = listing.stock.zero? ? I18n.t("marketplace.orders.errors.sold_out") : I18n.t("marketplace.orders.errors.stock", count: listing.stock)
      raise Refused.new(message, field: "quantity")
    end
  end

  # Le vendeur accepte : le stock est réservé (verrouillé, pour que deux
  # acceptations ne vendent pas la même dernière pièce).
  def accept!(note: nil)
    transaction do
      lock!
      raise Refused, I18n.t("marketplace.orders.errors.not_requested") unless requested?
      listing.lock!
      self.class.check_stock!(listing, quantity)
      self.class.check_dates!(listing, starts_on, ends_on, except: self) if listing.rental?
      listing.update_columns(stock: listing.stock - quantity, updated_at: Time.current) if reserves_stock?
      update!(status: "accepted", accepted_at: Time.current, seller_note: note.presence || seller_note)
    end
    MarketplaceMailer.order_event(self, "accepted").deliver_later
    self
  end

  def refuse!(note: nil)
    transaction do
      lock!
      raise Refused, I18n.t("marketplace.orders.errors.not_requested") unless requested?
      update!(status: "refused", refused_at: Time.current, seller_note: note)
    end
    MarketplaceMailer.order_event(self, "refused").deliver_later
    self
  end

  # L'un ou l'autre annule avant « Reçu » : le stock réservé revient.
  def cancel!(by:)
    transaction do
      lock!
      raise Refused, I18n.t("marketplace.orders.errors.closed") unless open?
      raise Refused, I18n.t("marketplace.orders.errors.payment_in_progress") if payments.exists?(status: "paid")
      release_stock! if accepted?
      update!(status: "cancelled", cancelled_at: Time.current, cancelled_by: by)
    end
    pending_payment&.send(:expire_open_checkout_session!)
    MarketplaceMailer.order_event(self, "cancelled").deliver_later
    self
  end

  # « Reçu », en Semos : le transfert de l'acheteur au vendeur part maintenant.
  # Un refus du registre (plancher, portefeuille) laisse l'échange accepté.
  def receive_with_semos!
    raise Refused, I18n.t("marketplace.orders.errors.not_accepted") unless accepted? && semos?
    transaction do
      lock!
      raise Refused, I18n.t("marketplace.orders.errors.not_accepted") unless accepted?
      entry = Semos::Transfer.transfer!(from: buyer, to: seller, amount: format("%.2f", amount_cents / 100.0),
                                        memo: I18n.t("marketplace.orders.transfer_memo", title: listing.title.truncate(100)))
      update!(status: "received", received_at: Time.current, semos_entry: entry)
    end
    self
  end

  # « Reçu », en don : le paiement en ligne à attendre (créé une fois, réutilisé).
  def donation_payment!
    raise Refused, I18n.t("marketplace.orders.errors.not_accepted") unless accepted? && donation?
    pending_payment || payments.create!(amount_cents: amount_cents, status: "pending", kind: "full")
  end

  # Le don est payé (webhook Stripe, ou encodage) : l'échange est reçu.
  def handle_payment_paid!(_payment)
    return unless accepted?
    update!(status: "received", received_at: Time.current)
    MarketplaceMailer.order_event(self, "received").deliver_later
  end

  # « du 8 novembre 2026 au 9 novembre 2026 (2 journées) », pour une location.
  def period_label
    return unless rental_period?
    I18n.t("marketplace.orders.period", count: quantity,
           from: I18n.l(starts_on, format: :long), to: I18n.l(ends_on, format: :long))
  end

  # Ce que Stripe et la compta affichent.
  def payment_description
    I18n.t("marketplace.orders.payment_description", title: listing.title.truncate(80), name: seller.display_name)
  end

  private

  def reserves_stock? = !listing.rental? && !listing.stock.nil?

  def release_stock!
    listing.lock!
    listing.update_columns(stock: listing.stock + quantity, updated_at: Time.current) if reserves_stock?
  end
end
