# Academy (2026-10-22) — UN CRÉNEAU d'un sondage de dates (`date`, et une plage
# horaire facultative) ou UNE QUESTION d'un sondage de réponses libres (`label`).
# Le hub est celui du sondage.
class PollItem < ApplicationRecord
  TIME_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/

  belongs_to :poll, inverse_of: :items
  scope_regime :hub, via: :poll # ISC-204
  has_many :answers, class_name: "PollAnswer", dependent: :delete_all

  normalizes :label, with: ->(l) { l.to_s.strip }
  normalizes :start_time, :end_time, with: ->(t) { t.to_s.strip.first(5) }

  validates :date, presence: true, if: -> { poll&.dates? }
  validates :label, presence: true, if: -> { poll&.questions? }
  validates :label, length: { maximum: 500 }
  validates :start_time, :end_time, format: { with: TIME_FORMAT }, allow_blank: true
  validate :ends_after_start

  # « 10:00–12:00 », « dès 10:00 », ou rien.
  def time_range
    return "" if start_time.blank? && end_time.blank?
    return start_time if end_time.blank?
    return end_time if start_time.blank?

    "#{start_time}–#{end_time}"
  end

  private

  def ends_after_start
    return if start_time.blank? || end_time.blank?
    return if end_time > start_time

    errors.add(:end_time, :after_start)
  end
end
