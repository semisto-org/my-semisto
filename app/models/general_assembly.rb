# Epic #355 — Phase 5. Une Assemblée Générale du hub : date de tenue, titre libre,
# notes, documents attachés (convocation, PV, comptes…). Rappel métier : l'AG accepte
# les nouveaux membres EFFECTIFS — les adhérents rejoignent sans passage par l'AG.
# Patron référentiel hub-scopé (PAS un recordable, exclu de l'API polymorphe).
class GeneralAssembly < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure # #405 — chaque structure tient sa propre AG

  has_many_attached :documents
  # Gouvernance (priorité 4) — les mandats au conseil que cette AG a conférés.
  has_many :appointed_board_mandates, class_name: "BoardMandate", foreign_key: :appointed_by_assembly_id,
           inverse_of: :appointed_by_assembly, dependent: :nullify
  # Priorité 4 — les exercices dont cette AG a approuvé les comptes. Une AG qui a
  # approuvé des comptes ne se supprime pas : l'approbation y renvoie.
  has_many :approved_fiscal_years, class_name: "FiscalYear", foreign_key: :approved_by_assembly_id,
           inverse_of: :approved_by_assembly
  # Priorité 6 — les budgets que cette AG a votés : même règle.
  has_many :approved_budgets, class_name: "Budget", foreign_key: :approved_by_assembly_id,
           inverse_of: :approved_by_assembly, dependent: :restrict_with_error
  before_destroy :keep_if_it_approved_accounts, prepend: true

  validates :held_on, presence: true

  scope :reverse_chronological, -> { order(held_on: :desc, id: :desc) }

  # « Prochaine AG » du hub (première date future, aujourd'hui compris) — mise en
  # avant dans Administratio, et consommée par My Semisto (P6 : « devenir effectif »
  # annonce « décision à l'AG du X »).
  # #405 — `structure:` restreint à une structure ; omis, la prochaine AG du hub
  # toutes structures confondues (comportement d'avant la phase 2).
  def self.next_for(hub, on: Date.current, structure: nil)
    scope = where(hub: hub).where(held_on: on..)
    scope = scope.where(structure_id: structure.id) if structure
    scope.order(:held_on, :id).first
  end

  def upcoming?(on = Date.current) = held_on >= on

  # Libellé d'affichage : titre saisi, sinon « AG du 12 juin 2026 » construit en vue.
  def display_title = title.presence

  private

  def keep_if_it_approved_accounts
    return if approved_fiscal_years.none?
    errors.add(:base, :assembly_approved_accounts, labels: approved_fiscal_years.map(&:label).to_sentence)
    throw :abort
  end
end
