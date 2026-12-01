# L'ACCORD D'UN MEMBRE À UNE VERSION DE LA CHARTE SEMOS (epic #826, P54, D32).
#
# Garde la version ET le texte exact accepté, valeurs de la règle comprises :
# c'est la preuve de ce qui a été lu. Un accord ne se modifie pas et ne
# s'efface pas ; une nouvelle version de la charte appelle un nouvel accord.
class SemosCharterAcceptance < ApplicationRecord
  belongs_to :member
  belongs_to :hub
  scope_regime :hub # ISC-204 — l'accord se donne dans le hub du portefeuille

  validates :version, numericality: { only_integer: true, greater_than: 0 }
  validates :version, uniqueness: { scope: :member_id }
  validates :body, :body_digest, :accepted_at, presence: true

  before_destroy { throw :abort }

  def readonly? = persisted? || super

  def self.latest_for(member)
    where(member_id: member.id).order(version: :desc).first
  end

  def self.current_for?(member)
    where(member_id: member.id, version: SemosCharter::VERSION).exists?
  end
end
