# 2026-11-04 — UN BADGE de Food Forest Hero : symbolique (aucun Semos), gagné
# une fois. Les badges de l'étape 3 : « Semeur » (la quête du Welcome Day).
# L'étape 6 en ajoute d'autres (niveaux, Semeur d'idées, Cœur de la tribu…).
class MemberBadge < ApplicationRecord
  # semeur      — la quête du Welcome Day (étape 3) ;
  # premier_pas — un premier engagement accepté ;
  # accomplie   — une mission accomplie ;
  # relais      — passer le relais avec un mot pour la suite ;
  # conteur     — trois nouvelles de mission données ;
  # idees       — une idée proposée devenue mission (« Semeur d'idées ») ;
  # pilier      — un an de présence.
  KEYS = %w[semeur premier_pas accomplie relais conteur idees pilier].freeze

  belongs_to :member
  belongs_to :awarded_by, class_name: "Member", optional: true

  validates :key, inclusion: { in: KEYS }, uniqueness: { scope: :member_id }

  # Idempotent : un badge déjà gagné ne se regagne pas.
  def self.award!(member, key, by: nil)
    find_or_create_by!(member: member, key: key) { |b| b.awarded_at = Time.current; b.awarded_by = by }
  rescue ActiveRecord::RecordNotUnique
    find_by!(member: member, key: key)
  end
end
