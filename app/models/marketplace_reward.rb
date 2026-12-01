# 2026-10-28 — LA RÉCOMPENSE D'UNE ANNONCE VALIDÉE (Michael) : 0,1 Semos à son
# auteur, versé par le pot commun du hub (`pot_payout`).
#
#   pending — décidée, pas encore versée : le pot est vide, ou l'auteur n'a pas
#             encore de portefeuille. Chaque nuit, `MarketplaceRewardsJob`
#             retente ; elle part dès que le pot est réalimenté ;
#   paid    — versée, l'écriture du registre est `semos_entry`.
#
# Une annonce ne rapporte qu'UNE fois, même validée à nouveau après une
# correction. Au-delà du plafond mensuel du hub (5 par défaut, Réglages ›
# Marketplace), l'annonce reçoit son badge mais pas de récompense.
class MarketplaceReward < ApplicationRecord
  AMOUNT_CENTS = 10 # 0,1 Semos
  DEFAULT_MONTHLY_CAP = 5
  STATUSES = %w[pending paid].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member
  belongs_to :marketplace_listing
  belongs_to :semos_entry, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :marketplace_listing_id, uniqueness: true

  scope :pending, -> { where(status: "pending") }

  def self.monthly_cap(hub)
    value = hub.settings.is_a?(Hash) ? hub.settings["marketplace_monthly_reward_cap"] : nil
    value.nil? ? DEFAULT_MONTHLY_CAP : value.to_i
  end

  def self.set_monthly_cap!(hub, value)
    cap = Integer(value.to_s.strip, exception: false)
    return false if cap.nil? || cap.negative?
    hub.update!(settings: (hub.settings || {}).merge("marketplace_monthly_reward_cap" => cap))
  end

  # Combien de récompenses ce membre a déjà reçues ce mois-ci dans ce hub.
  def self.count_this_month(hub, member, now: Time.current)
    where(hub: hub, member: member, created_at: now.all_month).count
  end

  # Décider la récompense d'une annonce qu'on vient de valider, puis tenter de
  # la verser. nil si l'annonce a déjà rapporté, ou si le plafond est atteint.
  def self.grant_for!(listing)
    return nil if exists?(marketplace_listing_id: listing.id)
    return nil if count_this_month(listing.hub, listing.member) >= monthly_cap(listing.hub)

    reward = create!(hub: listing.hub, member: listing.member, marketplace_listing: listing, amount_cents: AMOUNT_CENTS)
    reward.pay!
    reward
  end

  def self.pay_pending!
    pending.includes(:member, :marketplace_listing).find_each.count(&:pay!)
  end

  def pending? = status == "pending"
  def paid? = status == "paid"

  # Le versement : du pot commun du hub du portefeuille vers le portefeuille.
  # Rien ne lève : sans portefeuille ou sans Semos au pot, elle reste « à verser ».
  def pay!
    return false unless pending?
    wallet = SemosAccount.wallet_of(member)
    return false unless wallet
    pot = SemosAccount.system!(wallet.hub, :community_pot)
    return false if pot.balance_cents < amount_cents

    label = I18n.t("marketplace.reward.memo", title: marketplace_listing.title)
    transaction do
      entry = Semos::Ledger.post!(debit: pot, credit: wallet, amount_cents: amount_cents, kind: "pot_payout",
                                  source: self, source_label: label, memo: label)
      update!(status: "paid", semos_entry: entry, paid_at: Time.current)
    end
    true
  rescue Semos::Ledger::Error
    false
  end
end
