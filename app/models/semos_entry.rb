require "digest"

# UNE ÉCRITURE DU GRAND LIVRE SEMOS (epic #826, ISC-216→219 ; D5/D6 du plan).
#
# Chaque écriture débite un compte et en crédite un autre, d'un montant
# strictement positif (ISC-216 — garanti aussi en base). Elle ne s'écrit que par
# `Semos::Ledger`, qui verrouille les comptes, vérifie le plancher et chaîne
# l'écriture à la précédente.
#
# IMMUABLE (ISC-217) : une écriture enregistrée est en lecture seule et ne se
# détruit pas. Une erreur se corrige par une CONTRE-PASSATION — une écriture de
# sens inverse, visible, qui nomme celle qu'elle annule (`reversed_entry`).
#
# CHAÎNAGE (D5) : chaque écriture porte l'empreinte SHA-256 de la précédente et
# la sienne. Réécrire une ligne a posteriori, même directement en base, casse la
# chaîne — `Semos::Ledger.verify_chain` le dit, et dit où. L'empreinte couvre ce
# qui fait la monnaie (comptes, montant, sorte, date, provenance, règle, ordre) ;
# elle NE couvre PAS les textes libres (`memo`, `source_label`) ni l'auteur du
# geste (`created_by_id`), pour qu'une anonymisation RGPD (ISC-228) ou une fusion
# de doublons puisse les toucher sans casser le registre.
class SemosEntry < ApplicationRecord
  GENESIS_HASH = ("0" * 64).freeze

  # Sorte d'écriture → [sortes de compte débitables, sortes de compte créditables].
  KINDS = {
    "transfer"        => [ %w[member], %w[member] ],          # entre membres (D17 b)
    "purchase"        => [ %w[member], %w[pole] ],            # un débouché vendu par un pôle (D21)
    "initial_grant"   => [ %w[emission], %w[member] ],        # crédit à l'activation (P42)
    "volunteer_grant" => [ %w[emission], %w[member] ],        # heures « Semos » de la nuit (D7)
    "history_grant"   => [ %w[emission], %w[member] ],        # historique étalé (D35)
    "client_share"    => [ %w[emission], %w[member] ],        # part de facture offerte au client (D25)
    "invoice_fee"     => [ %w[emission], %w[community_pot] ], # part des factures au pot commun (D1)
    "pot_payout"      => [ %w[community_pot], %w[member pole] ], # rétribution décidée par le pilotage (D1)
    "demurrage"       => [ %w[member], %w[burn] ],            # la fonte (D4)
    "pole_burn"       => [ %w[pole], %w[burn] ],              # Semos honorés par un pôle, détruits (D27)
    "closing"         => [ %w[member emission], %w[member community_pot emission] ], # départ, fusion (D12/D15)
    "reversal"        => [ SemosAccount::KINDS, SemosAccount::KINDS ] # le miroir exact de l'écriture annulée
  }.freeze

  # Les dépenses qu'un membre (ou un pôle, ou le pot) décide : elles respectent le
  # plancher et ne partent pas d'un compte gelé. Les écritures du système (fonte,
  # contre-passation, clôture) ne sont pas des dépenses.
  SPENDING_KINDS = %w[transfer purchase pot_payout].freeze

  belongs_to :debit_account, class_name: "SemosAccount"
  belongs_to :credit_account, class_name: "SemosAccount"
  scope_regime :hub, via: :debit_account
  belongs_to :policy, class_name: "SemosPolicy", optional: true
  belongs_to :reversed_entry, class_name: "SemosEntry", optional: true
  has_one :reversal, class_name: "SemosEntry", foreign_key: :reversed_entry_id, dependent: :restrict_with_error
  belongs_to :source, polymorphic: true, optional: true
  belongs_to :created_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS.keys }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :occurred_on, :sequence, :prev_hash, :entry_hash, presence: true
  validates :reversed_entry, presence: true, if: -> { kind == "reversal" }
  validates :reversed_entry_id, absence: true, unless: -> { kind == "reversal" }
  validate :two_distinct_accounts

  before_destroy { raise ActiveRecord::ReadOnlyRecord, I18n.t("semos.errors.immutable") }

  scope :chronological, -> { order(:sequence) }

  # ISC-217 — une écriture enregistrée ne se modifie plus.
  def readonly? = persisted? || super

  def reversed? = reversal.present?

  # L'empreinte que cette écriture DEVRAIT porter, recalculée depuis ses champs.
  def compute_hash
    payload = [
      sequence, prev_hash, debit_account_id, credit_account_id, amount_cents, kind,
      occurred_on&.iso8601, source_type, source_id, policy_id, reversed_entry_id,
      canonical_json(policy_snapshot || {}), created_at&.utc&.iso8601(6)
    ].map { |v| v.nil? ? "" : v.to_s }.join("|")
    Digest::SHA256.hexdigest(payload)
  end

  # Neutralise les textes libres des écritures d'un membre (ISC-228) sans toucher
  # au registre : ni montants, ni comptes, ni empreintes. Le seul chemin d'écriture
  # sur une ligne existante, et il est nommé.
  def self.scrub_texts_for!(member)
    account_ids = SemosAccount.where(kind: "member", member_id: member.id).pluck(:id)
    return 0 if account_ids.empty?
    where(debit_account_id: account_ids).or(where(credit_account_id: account_ids))
      .update_all(memo: nil, source_label: nil)
  end

  private

  def two_distinct_accounts
    errors.add(:credit_account_id, :invalid) if debit_account_id.present? && debit_account_id == credit_account_id
  end

  def canonical_json(value)
    case value
    when Hash
      h = value.transform_keys(&:to_s)
      "{" + h.keys.sort.map { |k| "#{k.to_json}:#{canonical_json(h[k])}" }.join(",") + "}"
    when Array then "[" + value.map { |v| canonical_json(v) }.join(",") + "]"
    else value.to_json
    end
  end
end
