# Academy (2026-10-22) — LA RÉPONSE d'une personne à un sondage : son nom, et
# ses réponses créneau par créneau (oui / peut-être / non) ou question par
# question (texte libre).
#
# Un membre connecté est reconnu (`member`) : une seule réponse par membre et
# par sondage, qu'il corrige en revenant. Une personne sans compte reçoit un
# `edit_token` gardé dans son navigateur : elle corrige sa ligne, et seulement
# la sienne, tant que le sondage est ouvert.
class PollResponse < ApplicationRecord
  belongs_to :poll, inverse_of: :responses
  scope_regime :hub, via: :poll # ISC-204
  belongs_to :member, optional: true
  has_many :answers, class_name: "PollAnswer", inverse_of: :poll_response, dependent: :delete_all

  normalizes :name, with: ->(n) { n.to_s.squish }

  before_validation :ensure_edit_token, on: :create

  validates :name, presence: true, length: { maximum: 120 }
  validates :member_id, uniqueness: { scope: :poll_id }, allow_nil: true
  validate :poll_open

  # Enregistre le nom et les réponses en une fois. `values` : { item_id => "yes"
  # | "maybe" | "no" } pour des dates, { item_id => "texte" } pour des questions.
  # Un créneau sans choix vaut « non » ; une question laissée vide reste vide.
  def record!(name:, values:)
    values = (values || {}).to_h.transform_keys(&:to_s)
    transaction do
      self.name = name
      save!
      poll.items.each do |item|
        answer = answers.find { |a| a.poll_item_id == item.id } || answers.build(poll_item: item)
        raw = values[item.id.to_s]
        if poll.dates?
          answer.choice = PollAnswer::CHOICES.include?(raw.to_s) ? raw.to_s : "no"
        else
          answer.text = raw.to_s.strip
        end
        answer.save!
      end
    end
    self
  end

  def answer_for(item) = answers.find { |a| a.poll_item_id == item.id }

  private

  def ensure_edit_token
    self.edit_token ||= SecureRandom.urlsafe_base64(24)
  end

  def poll_open
    errors.add(:base, :poll_closed) if poll&.closed?
  end
end
