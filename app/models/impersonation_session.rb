# ISC-240 — journal auditable d'une prise d'identité superadmin.
#
# Garde-fou #131 (2FA reportée en v1.x, risque accepté — décision 2026-07-02 c) :
# la traçabilité repose sur trois piliers, dont celui-ci — le JOURNAL. Chaque
# prise d'identité crée une ligne (superadmin → target_user dans un hub) ;
# la sortie explicite pose `ended_at`. Table append-only : jamais de destruction.
#
# Ce n'est PAS de la donnée hub-scopée au sens de l'isolation (ISC-204) : c'est
# un enregistrement superadmin cross-hub qui *référence* un hub. D'où l'absence
# de `scope_regime` et l'exclusion explicite de l'API privée (ResourceRegistry).
class ImpersonationSession < ApplicationRecord
  belongs_to :superadmin, class_name: "User"
  belongs_to :target_user, class_name: "User"
  belongs_to :hub

  # Les Events créés pendant l'impersonation pointent ici (ISC-239). On ne
  # détruit jamais une session d'impersonation ; `nullify` reste un filet.
  has_many :events, dependent: :nullify

  # Au-delà de ce délai, une session encore ouverte est « oubliée » et signalée
  # dans le journal (garde-fou ISC-240).
  STALE_AFTER = 24.hours

  scope :recent, -> { order(started_at: :desc) }
  scope :open,   -> { where(ended_at: nil) }
  scope :closed, -> { where.not(ended_at: nil) }
  # Sessions ouvertes depuis trop longtemps (jamais quittées explicitement).
  scope :stale,  -> { open.where(started_at: ..STALE_AFTER.ago) }

  validates :started_at, presence: true

  # #1241 : les trois refus d'une prise d'identité, en un seul endroit pour
  # l'écran v1 et l'API de l'app : pas soi-même, pas un compte non humain (Nova,
  # comptes IA), pas de cible sans adhésion dans le hub choisi (sinon une session
  # naîtrait dans un hub où la personne n'a rien à voir). Rend la clé du refus
  # (`:not_self`, `:not_human`, `:not_member`), ou nil quand rien ne s'y oppose.
  # L'empilement (#892) se refuse plus loin, dans `ImpersonationGestures`.
  def self.refus(superadmin:, target:, hub:)
    return :not_self if target.id == superadmin.id
    return :not_human unless target.human?
    :not_member unless hub.memberships.exists?(user_id: target.id)
  end

  # ISC-1234 (#1241) — le rôle de la cible est figé À L'ENTRÉE, au MODÈLE.
  #
  # Au modèle et non dans le contrôleur : la création d'une ligne de journal est
  # le seul passage obligé, et c'est la même leçon que l'anti-empilement (#892)
  # — un invariant posé sur le chemin d'écriture ne s'oublie pas dans un second
  # appelant. Ici, cela vaut aussi pour les sessions fabriquées par les bancs :
  # elles portent le rôle réel, pas un trou qui laisserait croire au bug.
  #
  # `||=` : une valeur explicitement passée gagne, et une relecture ultérieure
  # ne réécrit jamais ce qui a été enregistré (c'est `on: :create`).
  before_validation :capturer_le_role_de_la_cible, on: :create

  def open? = ended_at.nil?

  def stale?(now = Time.current)
    open? && started_at.present? && started_at < (now - STALE_AFTER)
  end

  # Durée écoulée (bornée à maintenant tant que la session est ouverte).
  def elapsed(now = Time.current) = (ended_at || now) - started_at

  # Sortie : pose `ended_at` (idempotent — ne rouvre jamais une session close).
  def stop!(at: Time.current)
    update!(ended_at: at) if open?
  end

  private

  def capturer_le_role_de_la_cible
    return if target_role.present?
    return if hub_id.blank? || target_user_id.blank?

    self.target_role = Membership.find_by(hub_id: hub_id, user_id: target_user_id)&.role
  end
end
