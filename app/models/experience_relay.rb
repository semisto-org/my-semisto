# Semisto Experience (2026-10-08) — L'ADRESSE RELAIS d'une inscription.
#
# Chaque inscrit d'une session Experience a sa propre adresse
# (experience-<jeton>@in.terranova.semisto.org). Ce qu'il y envoie part chez le
# formateur ; ce que le formateur y envoie (ou écrit depuis My Semisto) part
# chez l'inscrit. Les deux répondent à l'adresse relais, jamais à l'autre : le
# formateur ne voit pas l'email de l'inscrit, l'inscrit ne voit pas celui du
# formateur (sauf si celui-ci signe de sa propre adresse en répondant).
#
# Le relais n'accepte que ses deux correspondants : tout autre expéditeur est
# refusé (ExperienceRelayMailbox). Le formateur se lit LIVE, sur la proposition
# retenue de la session.
class ExperienceRelay < ApplicationRecord
  HOST = ENV.fetch("INBOUND_EMAIL_HOST", "in.terranova.semisto.org").freeze
  # Un relais ne porte qu'une conversation humaine : au-delà, c'est une boucle
  # de réponses automatiques ou un abus, et on refuse.
  DAILY_LIMIT = 20

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project
  belongs_to :participant
  has_many :experience_messages, dependent: :destroy

  before_validation :ensure_token, on: :create
  validates :participant_id, uniqueness: { scope: :project_id }

  # Les jetons sont en minuscules : certains serveurs de messagerie abaissent la
  # partie locale d'une adresse, et le relais doit survivre au voyage.
  def self.find_by_address_token(token) = find_by(token: token.to_s.downcase)

  # Le relais d'un inscrit d'une session Experience, créé au besoin ; nil si la
  # session n'est pas une session Experience.
  def self.for_participant(participant)
    project = participant.recording&.bucket
    return nil unless project && ExperienceProposal.exists?(status: "selected", project_id: project.id)

    find_or_create_by!(project: project, participant: participant) { |r| r.hub = project.hub }
  rescue ActiveRecord::RecordNotUnique
    find_by(project: project, participant: participant)
  end

  def address = "experience-#{token}@#{HOST}"

  def proposal = @proposal ||= ExperienceProposal.includes(experience_trainer: :contact).find_by(status: "selected", project_id: project_id)
  def trainer = proposal&.experience_trainer

  def participant_email = participant.contact&.email.to_s.strip.downcase.presence
  def participant_name = participant.contact&.civil_name.to_s

  # Les adresses par lesquelles le formateur peut écrire : celle de son contact
  # et celle de son compte membre.
  def trainer_emails
    return [] unless trainer

    [ trainer.email, trainer.member&.email ].filter_map { |e| e.to_s.strip.downcase.presence }.uniq
  end

  # Le relais ne vit que tant que l'inscription vit et que la session a son
  # formateur.
  def open?
    trainer.present? && participant.recording&.status == "active" && participant.status != "cancelled"
  end

  def busy? = experience_messages.where(created_at: 24.hours.ago..).count >= DAILY_LIMIT

  private

  def ensure_token
    self.token ||= SecureRandom.alphanumeric(20).downcase
  end
end
