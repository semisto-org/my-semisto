# One person's answer to an interest test: when they could come, whether the price
# suits them, a word, and the e-mail that warns them once if the activity happens.
# One answer per e-mail: answering again replaces it.
class InterestAnswer < ApplicationRecord
  PRICE_ANSWERS = %w[yes too_expensive unsure].freeze

  belongs_to :interest_test

  normalizes :email, with: ->(v) { v.strip.downcase }
  normalizes :first_name, with: ->(v) { v.squish }
  normalizes :comment, with: ->(v) { v.strip }

  # Only what the test offers is kept.
  before_validation { self[:periods] = interest_test.periods & periods if interest_test }

  validates :email, presence: true, length: { maximum: 200 }, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validates :first_name, length: { maximum: 100 }
  validates :comment, length: { maximum: 1000 }
  validate :answers_the_questions, on: :public_form

  def periods = Array(self[:periods])

  def periods=(value)
    self[:periods] = Array(value).map(&:to_s)
  end

  private

  def answers_the_questions
    errors.add(:periods, I18n.t("interest_test.public.errors.period")) if periods.empty?
    return if interest_test.price_cents.nil?

    errors.add(:price_answer, I18n.t("interest_test.public.errors.price")) unless PRICE_ANSWERS.include?(price_answer)
  end
end
