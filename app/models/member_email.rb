# UNE ADRESSE SECONDAIRE d'une personne (2026-10-21, demande de Michael).
#
# « Certains membres ont plusieurs emails » — typiquement un designer freelance,
# sa Gmail perso et son adresse @semisto.org. C'est UNE personne : un Member, un
# User au plus, une adhésion par hub. L'adresse PRINCIPALE reste `Member#email`
# (et `User#email_address`) : c'est là que partent les notifications. Une
# secondaire, une fois CONFIRMÉE :
#
#   · ouvre la même porte — mot de passe, lien ou code de connexion, lien My
#     Semisto (`User.find_by_any_email`, `Member.find_by_any_email`) ;
#   · retrouve la même personne là où l'on résout quelqu'un par adresse —
#     adhésion en ligne, inscription Academy, contact du hub — au lieu d'en
#     créer une seconde (`Member.for_email!`).
#
# POURQUOI UNE CONFIRMATION. La secondaire est une clé de la porte. Ajoutée avec
# une faute de frappe, elle la donnerait à un inconnu : elle ne compte donc pour
# rien tant que le lien parti À cette adresse n'a pas été suivi. Une adresse en
# attente réserve seulement sa place (personne d'autre ne peut la prendre).
#
# POURQUOI SUR MEMBER, PAS SUR USER. Le Member est l'identité globale de la
# personne (ISC-207) ; tous les membres n'ont pas de compte, et c'est justement
# par l'adhésion qu'un doublon naît le plus souvent.
class MemberEmail < ApplicationRecord
  belongs_to :member
  scope_regime :global # ISC-204 — comme Member

  CONFIRMATION_EXPIRES_IN = 7.days

  normalizes :email, with: ->(e) { e.strip.downcase }
  validates :email, presence: true, uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validate :must_be_free
  # La trace de fusion (#549) de cette même adresse devient inutile : la
  # secondaire fait tout ce qu'elle faisait, et ouvre la porte en plus.
  after_create :absorb_merge_alias

  scope :confirmed, -> { where.not(confirmed_at: nil) }
  scope :pending,   -> { where(confirmed_at: nil) }

  # Le jeton meurt si l'adresse change ou si elle est déjà confirmée : un vieux
  # lien ne rouvre rien.
  generates_token_for :confirmation, expires_in: CONFIRMATION_EXPIRES_IN do
    [ email, confirmed_at&.to_i ]
  end

  def confirmed? = confirmed_at.present?

  def confirm!(now = Time.current)
    update!(confirmed_at: now) unless confirmed?
    self
  end

  # Envoie le lien de confirmation À l'adresse, et prévient l'adresse principale
  # qu'une clé vient d'être ajoutée (si ce n'était pas elle qui l'a voulu, elle le
  # sait — et la retire).
  def send_confirmation!
    MemberEmailsMailer.confirmation(self).deliver_later
    MemberEmailsMailer.added_notice(self).deliver_later if member.email.present?
  end

  # L'adresse secondaire devient la PRINCIPALE, l'ancienne principale devient
  # secondaire (confirmée : elle l'était de fait). Le compte suit : le User porte
  # la même adresse que son Member, sinon la connexion par mot de passe et les
  # notifications divergeraient.
  def make_primary!
    raise ActiveRecord::RecordInvalid, self unless confirmed?

    transaction do
      ancienne = member.email
      nouvelle = email
      user = member.user
      # Never proved, the former address waits for its confirmation like any other.
      proven = !user&.email_unproven?
      destroy!
      # Les deux écritures passent par `update_columns` le temps de l'échange :
      # pendant un instant l'ancienne adresse n'est plus nulle part, la nouvelle
      # nulle part ailleurs — les validations croisées refuseraient l'étape
      # intermédiaire sans raison.
      member.update_columns(email: nouvelle, updated_at: Time.current)
      user&.update_columns(email_address: nouvelle, email_unproven: false, updated_at: Time.current)
      member.secondary_emails.create!(email: ancienne, confirmed_at: (Time.current if proven))
    end
    member
  end

  # L'adresse est-elle libre pour CE membre ? Prise par un autre membre, un autre
  # compte, une trace de fusion d'un autre compte, ou déjà secondaire ailleurs :
  # non. Sa propre adresse principale : non plus (rien à ajouter).
  def self.taken_reason(email, member)
    email = email.to_s.strip.downcase
    return :own_primary if member && member.email == email
    return :taken if Member.where(email: email).where.not(id: member&.id).exists?
    return :taken if User.where(email_address: email).where.not(member_id: member&.id).exists?
    user_id = member&.user&.id
    return :taken if UserEmailAlias.where(email_address: email).where.not(user_id: user_id).exists?
    nil
  end

  private

  def absorb_merge_alias
    user_id = member.user&.id
    UserEmailAlias.where(email_address: email, user_id: user_id).delete_all if user_id
  end

  def must_be_free
    return if email.blank?
    reason = self.class.taken_reason(email, member)
    errors.add(:email, reason) if reason
  end
end
