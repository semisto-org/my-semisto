# Academy (2026-10-07) — UN CODE PROMO d'inscription.
#
# Réglage hub-scopé (patron TrainingType/TrainingLocation, ISC-204), PAS un
# recordable : un code n'est pas du contenu de projet. On le configure dans
# Academy › Réglages › Codes promo, on l'active pour une ou plusieurs activités,
# et la personne le tape dans le formulaire d'inscription publique.
#
# TROIS FAÇONS DE RÉDUIRE (`discount_kind`) :
#   • percent — un pourcentage du prix (`percent_off`, 1 à 100) ;
#   • amount  — un montant retiré (`amount_cents`) ;
#   • price   — un PRIX CIBLE (`amount_cents`) : « 980 € → 790 € ». C'est la
#     façon dont l'équipe pense la réduction d'une édition (Michael, 2026-10-07),
#     et elle reste juste si le tarif bouge : la réduction est ce qu'il faut
#     retirer au prix pour tomber sur la cible, jamais un montant figé.
#
# La réduction porte sur le prix COMPLET de l'inscription (tarif ou pack). Elle
# ne rend jamais un prix négatif, et une cible au-dessus du prix ne réduit rien.
#
# Validité (`starts_on`/`ends_on`) et plafond d'utilisations (`max_uses`) sont
# optionnels. Une UTILISATION, c'est une inscription vivante (non annulée) qui
# porte le code : une annulation rend sa place au plafond.
class PromoCode < ApplicationRecord
  KINDS = %w[percent amount price].freeze
  EDITABLE_ATTRIBUTES = [ :code, :label, :discount_kind, :percent_off, :amount_euros,
                          :starts_on, :ends_on, :max_uses, :active, { activity_ids: [] } ].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204

  has_many :promo_code_activities, dependent: :delete_all
  has_many :activities, through: :promo_code_activities, source: :project
  # Un code déjà utilisé ne se supprime pas : les inscriptions le citent. On le
  # désactive (`active: false`) — c'est ce que propose l'écran.
  has_many :participants, dependent: :restrict_with_error
  # 2026-10-28 (Michael) — un code né d'un bon Semos « visite » : valable pour
  # TOUTE activité d'un type, à usage unique, rattaché au bon qui l'a payé.
  belongs_to :training_type, optional: true
  belongs_to :semos_redemption, optional: true
  # 2026-12-09 : un code né d'un bon-cadeau : chaque utilisation est une place
  # DÉJÀ PAYÉE (par l'acheteur·euse du bon), pas une réduction.
  belongs_to :gift_voucher, optional: true

  normalizes :code, with: ->(c) { c.to_s.strip.upcase.gsub(/\s+/, "") }

  validates :code, presence: true, length: { maximum: 40 },
                   format: { with: /\A[A-Z0-9_-]+\z/, allow_blank: true }
  validate :code_unique_in_hub
  validates :discount_kind, inclusion: { in: KINDS }
  validates :percent_off, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 100 },
                          if: -> { discount_kind == "percent" }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }, if: -> { discount_kind == "amount" }
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, if: -> { discount_kind == "price" }
  validates :max_uses, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :ends_after_start
  validate :activities_of_the_hub

  # Pourquoi un code est refusé à la saisie. L'écran public dit la raison, sans
  # rien révéler d'autre que ce que la personne a tapé.
  class Refused < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(reason.to_s)
    end
  end

  # Le code tapé par la personne, retrouvé dans le hub sans tenir compte de la
  # casse ni des espaces. nil si rien ne correspond.
  def self.lookup(hub, raw)
    normalized = raw.to_s.strip.upcase.gsub(/\s+/, "")
    return nil if normalized.blank?

    hub.promo_codes.find_by("LOWER(code) = ?", normalized.downcase)
  end

  # Le formulaire saisit des euros (« 790 » ou « 790,50 »).
  def amount_euros = amount_cents && (amount_cents / 100.0)

  def amount_euros=(value)
    raw = value.to_s.strip.tr(",", ".")
    self.amount_cents = raw.blank? ? nil : (BigDecimal(raw) * 100).round.to_i
  rescue ArgumentError
    self.amount_cents = nil
  end

  def percent_off=(value)
    super(value.presence)
  end

  def max_uses=(value)
    super(value.presence)
  end

  # La réduction (en cents) sur un prix donné. Jamais plus que le prix.
  def discount_for(price_cents)
    price = price_cents.to_i
    return 0 unless price.positive?

    off = case discount_kind
    when "percent" then (price * percent_off.to_i / 100.0).round
    when "amount"  then amount_cents.to_i
    when "price"   then price - amount_cents.to_i
    else 0
    end
    off.clamp(0, price)
  end

  def uses_count = participants.where.not(status: "cancelled").count
  def remaining_uses = max_uses && [ max_uses - uses_count, 0 ].max

  def started?(today = Date.current) = starts_on.nil? || starts_on <= today
  def expired?(today = Date.current) = ends_on.present? && ends_on < today
  def exhausted? = max_uses.present? && uses_count >= max_uses

  # L'état lu d'un coup d'œil sur la liste : actif, désactivé, pas encore
  # ouvert, expiré, épuisé.
  def state(today = Date.current)
    return :inactive unless active?
    return :upcoming unless started?(today)
    return :expired if expired?(today)
    return :exhausted if exhausted?
    :valid
  end

  # Lève Refused si ce code ne peut pas servir à cette activité aujourd'hui.
  def check!(activity, today: Date.current)
    raise Refused, :inactive unless active?
    raise Refused, :not_for_activity unless for_activity?(activity)
    raise Refused, :not_started unless started?(today)
    raise Refused, :expired if expired?(today)
    raise Refused, :exhausted if exhausted?
    self
  end

  # Activé pour cette activité, ou pour tout son type d'activité.
  def for_activity?(activity)
    return true if training_type_id.present? && activity.training_type_id == training_type_id
    promo_code_activities.exists?(project_id: activity.id)
  end

  # Le libellé public de la réduction : « −20 % », « −150,00 € », « prix 790,00 € ».
  def summary
    return I18n.t("promo_codes.summary.gift_voucher") if gift_voucher_id.present?

    case discount_kind
    when "percent" then I18n.t("promo_codes.summary.percent", percent: percent_off)
    when "amount"  then I18n.t("promo_codes.summary.amount", amount: euros(amount_cents))
    when "price"   then I18n.t("promo_codes.summary.price", amount: euros(amount_cents))
    end
  end

  # Ce que le formulaire public lit pour recalculer le total sans tout recharger.
  def public_payload
    { code: code, kind: discount_kind, percent_off: percent_off, amount_cents: amount_cents, summary: summary }
  end

  private

  def euros(cents) = ActiveSupport::NumberHelper.number_to_currency(cents.to_i / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")

  def code_unique_in_hub
    return if code.blank? || hub_id.blank?

    taken = PromoCode.where(hub_id: hub_id).where("LOWER(code) = ?", code.downcase).where.not(id: id).exists?
    errors.add(:code, :taken) if taken
  end

  def ends_after_start
    return if starts_on.blank? || ends_on.blank? || ends_on >= starts_on

    errors.add(:ends_on, :before_start, message: I18n.t("promo_codes.errors.ends_before_start"))
  end

  # Aucune activité d'un autre hub ne se glisse ici (ISC-204), ni un projet qui
  # n'est pas une activité Academy.
  def activities_of_the_hub
    foreign = activities.reject { |p| p.hub_id == hub_id && p.academy? }
    errors.add(:activity_ids, :invalid, message: I18n.t("promo_codes.errors.foreign_activity")) if foreign.any?
    errors.add(:training_type_id, :invalid) if training_type && training_type.hub_id != hub_id
  end
end
