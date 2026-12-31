# T8 Réunions (ISC-831, #997) — une ACTION OUBLIÉE : un engagement que Nova a lu
# dans la matière de la réunion (ordre du jour, notes de chacun, fil de
# commentaires, transcript quand il existe) et qui ne figure PAS au relevé.
#
# C'est une SUGGESTION, et le mot est tenu : rien ne rejoint le relevé tout
# seul. Un humain accepte d'un clic — et c'est ce clic, pas le job, qui fait
# naître une vraie `MeetingAction`. Même régime que `Plant::Suggestion`
# (ISC-803), pour la même raison : l'IA propose, l'humain engage.
class MeetingActionSuggestion < ApplicationRecord
  # Accepter deux fois la même suggestion créerait deux lignes au relevé — un
  # refus nommé, que l'écran et l'API traduisent (409).
  class AlreadyResolved < StandardError; end

  PENDING = "pending".freeze
  ACCEPTED = "accepted".freeze
  DISMISSED = "dismissed".freeze
  STATUSES = [ PENDING, ACCEPTED, DISMISSED ].freeze

  belongs_to :schedule_entry
  belongs_to :meeting_action, optional: true
  belongs_to :resolved_by, class_name: "User", optional: true

  validates :body, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: PENDING) }
  scope :ordered, -> { order(:id) }

  def pending? = status == PENDING
  def accepted? = status == ACCEPTED
  def dismissed? = status == DISMISSED

  # LE geste d'acceptation — écran, API et console passent tous ici (règle
  # spine). Il fait DEUX choses indissociables, dans une transaction : la ligne
  # du relevé naît, et la suggestion cesse d'attendre.
  #
  # `created_by: User.nova` et non l'humain qui accepte : le texte de la ligne
  # est celui de Nova, et l'app signe Nova ce que Nova a écrit. Qui a accepté
  # reste lisible ici, sur `resolved_by` — la décision est humaine, la rédaction
  # ne l'est pas, et la fiche ne mélange pas les deux.
  def accept!(by:)
    raise AlreadyResolved unless pending?

    transaction do
      action = schedule_entry.meeting_actions.create!(
        body: body.to_s.squish, created_by: User.nova,
        position: (schedule_entry.meeting_actions.maximum(:position) || -1) + 1
      )
      update!(status: ACCEPTED, meeting_action: action, resolved_by: by, resolved_at: Time.current)
      broadcast
      action
    end
  end

  # Écarter : la suggestion ne réapparaît pas, et la trace de qui l'a écartée
  # reste. On ne DÉTRUIT pas — savoir que Nova avait proposé quelque chose et
  # qu'on a dit non vaut mieux qu'un trou.
  def dismiss!(by:)
    raise AlreadyResolved unless pending?

    update!(status: DISMISSED, resolved_by: by, resolved_at: Time.current)
    broadcast
  end

  # Rejoue la liste des suggestions chez tous les abonnés de la page — même
  # mécanique record-level que l'ODJ et le relevé (D6). Sur le flux
  # [entry, :minutes], celui de la carte du compte rendu.
  def self.broadcast(entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ entry, :minutes ],
      target: ActionView::RecordIdentifier.dom_id(entry, :meeting_suggestions_stream),
      partial: "schedule_entries/minutes/suggestions",
      locals: { entry: entry }
    )
  end

  private

  def broadcast = self.class.broadcast(schedule_entry)
end
