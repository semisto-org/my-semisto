# Epic #355 — Phase 1. Barème de cotisation d'un hub : le montant valide pour un type
# d'adhésion sur une période (2026 : adhérent 20 €, effectif 60 €). Patron référentiel
# hub-scopé (montants en cents, PAS un recordable, exclu de l'API polymorphe).
class MembershipFeeRate < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure # #405 — un barème PAR structure

  validates :membership_type, inclusion: { in: MemberEnrollment::MEMBERSHIP_TYPES }
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :valid_from, presence: true
  validate :valid_until_after_valid_from

  # P2 — garde au niveau MODÈLE (pas seulement contrôleur) : une période déjà
  # commencée a pu servir à calculer des cotisations — on ne la supprime pas.
  before_destroy :forbid_destroying_started_period

  def started? = valid_from <= Date.current

  # Tarif valide pour un type + une date : période commencée et non close à `on`,
  # la plus récente si plusieurs périodes se chevauchent. nil si aucune ne couvre.
  # #405 — le barème est propre à UNE structure ; `structure:` omis = structure par
  # défaut du hub, ce qui laisse tous les appels de phase 1 exacts.
  def self.rate_for(hub:, membership_type:, on: Date.current, structure: nil)
    where(hub: hub, membership_type: membership_type, structure: structure || Structure.default_for(hub))
      .where(valid_from: ..on)
      .where("valid_until IS NULL OR valid_until >= ?", on)
      .order(:valid_from, :id)
      .last
  end

  # Montant (cents) valide pour un type + une date ; nil si aucun barème ne couvre.
  def self.amount_for(hub:, membership_type:, on: Date.current, structure: nil)
    rate_for(hub: hub, membership_type: membership_type, on: on, structure: structure)&.amount_cents
  end

  def amount_euros = amount_cents.to_i / 100.0

  private

  def forbid_destroying_started_period
    return unless started?
    errors.add(:base, :started_period_undeletable)
    throw :abort
  end

  def valid_until_after_valid_from
    return if valid_until.blank? || valid_from.blank?
    errors.add(:valid_until, :invalid) if valid_until < valid_from
  end
end
