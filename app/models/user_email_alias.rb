# #549 — l'email d'un compte absorbé par une fusion (décision Michael 2026-08-18) :
# il ne permet plus de se connecter, mais il continue d'identifier le survivant
# partout où on résout quelqu'un par adresse (Action Mailbox en tête — les emails
# transférés arrivent encore).
class UserEmailAlias < ApplicationRecord
  belongs_to :user
  scope_regime :global # ISC-204 — comme User

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  validates :email_address, presence: true, uniqueness: { case_sensitive: false }
  # Un alias ne doit jamais faire d'ombre à un compte vivant : la fusion détruit
  # l'absorbé AVANT de poser son email ici.
  validate :must_not_shadow_live_account

  private

  def must_not_shadow_live_account
    return if email_address.blank?
    if User.exists?(email_address: email_address)
      errors.add(:email_address, I18n.t("errors.user_email_alias.shadows_account",
        default: "appartient encore à un compte actif"))
    end
  end
end
