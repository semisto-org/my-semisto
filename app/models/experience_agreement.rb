# Semisto Experience (2026-10-07) — LA CONVENTION que signe un formateur.
#
# Versionnée : publier un nouveau texte crée une nouvelle version ; une
# proposition garde la version qu'elle a acceptée (`experience_proposals.
# experience_agreement_id`), si bien que changer la convention demain ne
# réécrit pas ce que Julien a signé hier. Le texte est saisi par la
# coordination (Academy › Experience › Convention), dans l'éditeur riche
# (titres, listes, gras — Michael, 2026-10-12).
class ExperienceAgreement < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :published_by, class_name: "User", optional: true
  has_many :experience_proposals, dependent: :restrict_with_error

  has_rich_text :body

  validates :body, presence: true
  validates :version, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :hub_id }

  before_validation :next_version, on: :create

  def self.current_for(hub) = where(hub_id: hub.id).order(version: :desc).first

  private

  def next_version
    self.version ||= (self.class.where(hub_id: hub_id).maximum(:version) || 0) + 1
  end
end
