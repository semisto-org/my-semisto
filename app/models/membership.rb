class Membership < ApplicationRecord
  ROLES = %w[admin member].freeze

  belongs_to :user
  belongs_to :hub
  scope_regime :hub # ISC-204

  validates :role, inclusion: { in: ROLES }
  validates :user_id, uniqueness: { scope: :hub_id }

  # Last-admin guard (issue #30). A hub must always keep at least one admin, so
  # the only remaining admin can neither leave nor be removed. Enforced at the
  # model level (not just the controller) so the polymorphic API spine and any
  # other caller can't bypass it. `removable?` is the cheap controller check;
  # the before_destroy is the real backstop.
  before_destroy :ensure_not_last_admin

  # Epic #355 P6 (critère verrouillé) — un accès staff à un hub implique l'adhésion
  # ASBL dans ce hub (le gate My Semisto = adhésion). Idempotent ; no-op si le user
  # n'a pas encore de Member (IA, ou lien posé plus tard — couvert par le hook User).
  after_create :ensure_member_enrollment

  def admin? = role == "admin"

  # An admin is the last one when no other admin exists in the same hub.
  def last_admin? = admin? && !hub.memberships.where(role: "admin").where.not(id: id).exists?

  def removable? = !last_admin?

  # 2026-12 (C5) : le dernier admin ne redevient pas membre, pour la même raison
  # qu'il ne part pas (un hub sans admin n'a plus personne pour le régler). La
  # garde ne couvrait que le départ : « Membre » dans le menu de rôle laissait le
  # hub sans admin. Rend false sans rien écrire ; l'écran v1 et l'API le disent.
  def changer_role!(nouveau)
    return false if nouveau.to_s != "admin" && last_admin?

    update!(role: nouveau)
  end

  # Remove this person from the hub: drop the membership and every
  # ProjectMembership they hold in the hub's projects, in one transaction.
  # Recordings they created are untouched (creator is preserved — no cascade).
  # Returns false (without touching anything) if this is the last admin.
  def leave!
    return false unless removable?
    transaction do
      ProjectMembership.where(user_id: user_id, project_id: hub.projects.select(:id)).delete_all
      destroy!
    end
    true
  end

  private

  def ensure_not_last_admin
    throw(:abort) if last_admin?
  end

  def ensure_member_enrollment
    return unless user&.member
    MemberEnrollment.ensure_for!(user.member, hub_id)
  end
end
