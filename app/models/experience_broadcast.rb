# Semisto Experience (2026-10-08) — UN EMAIL GROUPÉ d'un formateur aux inscrits
# de sa session, avec copie à la coordination Academy.
#
# Les inscrits ne voient pas les adresses les uns des autres (copie cachée), et
# le formateur ne les voit pas non plus : il écrit depuis My Semisto, Terranova
# envoie, un email par inscrit qui répond à son adresse relais (étape 4) : la
# réponse arrive chez le formateur, sans révéler d'adresse.
class ExperienceBroadcast < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project
  belongs_to :experience_trainer

  normalizes :subject, with: ->(s) { s.to_s.strip }

  validates :subject, presence: true, length: { maximum: 160 }
  validates :body, presence: true
  validate :same_hub

  scope :recent_first, -> { order(created_at: :desc) }

  # Les inscrits vivants (ni annulés, ni en liste d'attente).
  def self.recipients(project)
    Recording.active.where(recordable_type: "Participant", bucket_id: project.id)
             .preload(recordable: :contact).map(&:recordable)
             .select { |p| p.status.in?(%w[registered confirmed]) }
  end

  # Leurs adresses, une fois chacune.
  def self.recipient_emails(project)
    recipients(project).filter_map { |p| p.contact&.email.presence&.strip&.downcase }.uniq
  end

  private

  def same_hub
    errors.add(:base, :foreign) if [ project, experience_trainer ].compact.any? { |r| r.hub_id != hub_id }
  end
end
