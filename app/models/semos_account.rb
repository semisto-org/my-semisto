# UN COMPTE SEMOS (epic #826, ISC-216 ; décisions D6/D8/D20/D21 du plan Semos).
#
# Cinq sortes de comptes :
#   member        — le portefeuille d'une personne. GLOBAL : un seul par membre,
#                   tous hubs confondus. Il est DOMICILIÉ dans un hub (`hub_id`),
#                   celui dont la règle (`SemosPolicy`) s'applique à lui :
#                   plancher, fonte, crédit initial.
#   pole          — le portefeuille d'un pôle (Academy, Pépinière-école…) : il
#                   encaisse les débouchés qu'il vend (D21).
#   emission      — la contrepartie de toute création de Semos. Son solde est
#                   négatif par construction : c'est la masse émise, en miroir.
#   community_pot — le pot commun du hub, la « caisse » de l'ASBL (D1/D20) :
#                   il reçoit la part des factures.
#   burn          — la destination de la fonte et des Semos honorés par les
#                   pôles (D4/D27). Rien n'en ressort, sauf une contre-passation.
#
# Le propriétaire est une colonne explicite par sorte (`member_id`, `pole_id`),
# pas une association polymorphe : la base garantit l'intégrité, et la probe de
# fusion des doublons (`UserMerge`) voit la référence aux membres.
#
# Le solde n'est JAMAIS stocké (ISC-219) : crédits moins débits.
#
# Une personne liée à un compte IA n'existe pas (ISC-209) : seul un `Member` —
# un humain — porte un portefeuille, et un User IA n'a pas de Member.
class SemosAccount < ApplicationRecord
  KINDS = %w[member pole emission community_pot burn].freeze
  SYSTEM_KINDS = %w[emission community_pot burn].freeze
  STATUSES = %w[active frozen closed].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204 — le portefeuille membre est domicilié dans un hub
  belongs_to :member, optional: true
  belongs_to :pole, optional: true

  has_many :debits, class_name: "SemosEntry", foreign_key: :debit_account_id, dependent: :restrict_with_error
  has_many :credits, class_name: "SemosEntry", foreign_key: :credit_account_id, dependent: :restrict_with_error

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :member, presence: true, if: :member_wallet?
  validates :pole, presence: true, if: :pole_wallet?
  validates :member_id, absence: true, unless: :member_wallet?
  validates :pole_id, absence: true, unless: :pole_wallet?
  validates :kind, uniqueness: { scope: :hub_id }, if: :system?
  validate :one_open_wallet_per_owner
  validate :pole_in_same_hub

  before_destroy { throw :abort } # un compte se gèle ou se clôt, il ne disparaît pas

  scope :open, -> { where.not(status: "closed") }
  scope :wallets, -> { where(kind: "member") }

  # Les trois comptes système du hub et un portefeuille par pôle, créés à la
  # demande. Idempotent.
  def self.ensure_for!(hub)
    SYSTEM_KINDS.each { |kind| hub.semos_accounts.find_or_create_by!(kind: kind) }
    hub.poles.find_each { |pole| for_pole!(pole) }
    hub.semos_accounts.reload
  end

  def self.system!(hub, kind)
    raise ArgumentError, "compte système inconnu : #{kind}" unless SYSTEM_KINDS.include?(kind.to_s)
    hub.semos_accounts.find_or_create_by!(kind: kind.to_s)
  end

  def self.for_pole!(pole)
    open.find_by(kind: "pole", pole_id: pole.id) ||
      create!(hub_id: pole.hub_id, kind: "pole", pole: pole, activated_at: Time.current)
  end

  # Le portefeuille ouvert d'un membre, quel que soit son hub de domiciliation.
  def self.wallet_of(member)
    return nil if member.nil?
    open.find_by(kind: "member", member_id: member.id)
  end

  def member_wallet? = kind == "member"
  def pole_wallet? = kind == "pole"
  def system? = SYSTEM_KINDS.include?(kind)
  def active? = status == "active"
  # Pas `frozen?` : ce nom appartient à Ruby (objet gelé), Active Record s'en sert.
  def frozen_wallet? = status == "frozen"
  def closed? = status == "closed"

  # Solde dérivé (ISC-219). `as_of:` borne aux écritures datées jusqu'à ce jour.
  def balance_cents(as_of: nil)
    credit_scope = SemosEntry.where(credit_account_id: id)
    debit_scope = SemosEntry.where(debit_account_id: id)
    if as_of
      credit_scope = credit_scope.where(occurred_on: ..as_of)
      debit_scope = debit_scope.where(occurred_on: ..as_of)
    end
    credit_scope.sum(:amount_cents) - debit_scope.sum(:amount_cents)
  end

  # Le plancher sous lequel une dépense est refusée. `nil` = aucun plancher
  # (le compte d'émission descend à mesure qu'il crée).
  def floor_cents(on: Date.current)
    case kind
    when "member" then SemosPolicy.in_force_on(hub, on)&.member_floor_cents || 0
    when "pole", "community_pot", "burn" then 0
    when "emission" then nil
    end
  end

  # Toutes les écritures du compte, dans l'ordre du registre.
  def entries
    SemosEntry.where(debit_account_id: id).or(SemosEntry.where(credit_account_id: id)).order(:sequence)
  end

  # Libellé lisible du compte (journaux, messages d'erreur).
  def label
    case kind
    when "member" then member&.name || I18n.t("semos.accounts.kinds.member")
    when "pole" then pole&.label || I18n.t("semos.accounts.kinds.pole")
    else I18n.t("semos.accounts.kinds.#{kind}")
    end
  end

  def freeze_wallet!(at: Time.current) = update!(status: "frozen", frozen_at: at)
  def unfreeze_wallet! = update!(status: "active", frozen_at: nil)

  private

  def one_open_wallet_per_owner
    return if closed?
    if member_wallet? && member_id &&
       self.class.open.where(kind: "member", member_id: member_id).where.not(id: id).exists?
      errors.add(:member_id, :taken)
    end
    if pole_wallet? && pole_id &&
       self.class.open.where(kind: "pole", pole_id: pole_id).where.not(id: id).exists?
      errors.add(:pole_id, :taken)
    end
  end

  def pole_in_same_hub
    errors.add(:pole_id, :invalid) if pole && pole.hub_id != hub_id
  end
end
