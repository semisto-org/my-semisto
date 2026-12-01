# Semisto Experience (2026-10-07) — UN FORMATEUR INVITÉ et son lien personnel.
#
# Le formateur est un Contact du hub (annuaire Academy, #1480), pas un User :
# il n'a pas besoin d'un compte Terranova. Son lien (`/experience/:token`) lui
# montre les dates ouvertes et ses propositions. Le jeton est long et non
# devinable ; le régénérer coupe l'ancien lien.
#
# L'adhésion à l'ASBL fait partie de la convention (Michael, 2026-10-07) : on
# la lit sur le Member du contact (lien membre, puis e-mail), dans le hub du
# formateur. Elle ne bloque pas le choix d'une proposition (#1509) ; retenir
# celle d'un formateur pas en ordre lui envoie la demande de cotisation
# (Experience::MembershipRequest, Michael 2026-10-13).
class ExperienceTrainer < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :contact
  belongs_to :invited_by, class_name: "User", optional: true
  has_many :experience_proposals, dependent: :restrict_with_error
  has_many :experience_broadcasts, dependent: :restrict_with_error
  has_many :expenses, dependent: :nullify

  has_secure_token :token, length: 32

  validates :contact_id, uniqueness: { scope: :hub_id }
  validate :contact_of_the_hub

  # Le formateur d'un contact, créé au besoin (et le contact rangé dans
  # l'annuaire Academy).
  def self.for_contact!(hub:, contact:, invited_by: nil)
    contact.ranger_dans_academy!
    find_or_create_by!(hub: hub, contact: contact) { |t| t.invited_by = invited_by }
  end

  # Les formateurs d'un membre de My Semisto, TOUS HUBS : ses contacts liés
  # (member_id) ou à son adresse — la même résolution que l'accès aux activités.
  def self.for_member(member)
    return none if member.nil?

    joins(:contact).where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
                          id: member.id, email: member.email.to_s.strip.downcase)
  end

  # Les sessions dont CE membre est le formateur retenu (via sa proposition).
  def self.projects_for_member(member)
    Project.where(id: ExperienceProposal.where(status: "selected", experience_trainer_id: for_member(member).select(:id))
                                       .select(:project_id))
  end

  def name = contact.display_name
  # Le prénom, pour s'adresser au formateur (« Bonjour John », tutoiement).
  def first_name = contact.first_name.to_s.strip.presence || name
  def email = contact.email

  def member
    contact.member || Member.find_by_any_email(contact.email)
  end

  # Son adhésion dans le hub du formateur (nil s'il n'en a pas).
  def enrollment
    member&.member_enrollments&.find_by(hub_id: hub_id)
  end

  # Membre = en ordre de cotisation (payée ou offerte) dans ce hub.
  def asbl_member? = enrollment&.in_good_standing? || false

  # :member (en ordre), :requested (une cotisation l'attend) ou :none.
  def membership_state
    e = enrollment
    return :none if e.nil?
    return :member if e.in_good_standing?

    e.membership_fees.pending.exists? ? :requested : :none
  end

  private

  def contact_of_the_hub
    errors.add(:contact, :foreign) if contact && contact.hub_id != hub_id
  end
end
