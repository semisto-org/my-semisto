# « Ça te tenterait ? » : the interest test of an idea of the Academy notebook. Its
# link (`/interest/:token`) is public, without an account; the answers are read by
# the team only, on the page of the idea.
class InterestTest < ApplicationRecord
  MAX_PERIODS = 8
  MAX_PERIOD_LENGTH = 60

  belongs_to :idea_note
  has_many :answers, class_name: "InterestAnswer", dependent: :destroy
  has_secure_token :token

  normalizes :question, with: ->(v) { v.squish }
  normalizes :intro, with: ->(v) { v.strip }

  validates :question, presence: true, length: { maximum: 160 }
  validates :intro, length: { maximum: 1000 }
  validates :price_cents, numericality: { only_integer: true, greater_than: 0, less_than: 10_000_000 }, allow_nil: true
  validate :periods_are_readable
  validate :price_kept_once_answered, on: :update

  def hub = idea_note.hub
  def open? = closed_at.nil?
  def close! = update!(closed_at: closed_at || Time.current)
  def reopen! = update!(closed_at: nil)

  def periods = Array(self[:periods])
  def periods=(value)
    self[:periods] = Array(value).map { |p| p.to_s.squish }.compact_blank.uniq { |p| p.downcase }
  end

  # ── What the answers say ───────────────────────────────────────────────────
  # [{ label, count, yes }], the most wanted first: `yes` are the people who can come
  # then AND say yes to the price.
  def period_counts
    rows = answers.to_a
    periods.map do |label|
      chosen = rows.select { |a| a.periods.include?(label) }
      { label: label, count: chosen.size, yes: chosen.count { |a| a.price_answer == "yes" } }
    end.sort_by.with_index { |r, i| [ -r[:count], -r[:yes], i ] }
  end

  def price_counts = InterestAnswer::PRICE_ANSWERS.index_with { |key| answers.to_a.count { |a| a.price_answer == key } }

  # The period most people chose, or nil as long as nobody did.
  def preferred = period_counts.first&.then { |best| best if best[:count].positive? }

  def to_notify = answers.to_a.count { |a| a.notified_at.nil? }

  # Two cards of the same idea become one: the answers follow. A yes to another price
  # says nothing about this one.
  def absorb!(other)
    known = answers.pluck(:email)
    update!(periods: (periods + other.periods).first(MAX_PERIODS))
    other.answers.where.not(email: known).find_each do |answer|
      answer.update_columns(interest_test_id: id, price_answer: (answer.price_answer if other.price_cents == price_cents))
    end
    answers.reset
    other.reload
  end

  private

  def periods_are_readable
    errors.add(:base, I18n.t("interest_test.errors.no_period")) if periods.empty?
    errors.add(:base, I18n.t("interest_test.errors.too_many_periods", max: MAX_PERIODS)) if periods.size > MAX_PERIODS
    errors.add(:base, I18n.t("interest_test.errors.long_period", max: MAX_PERIOD_LENGTH)) if periods.any? { |p| p.length > MAX_PERIOD_LENGTH }
  end

  def price_kept_once_answered
    errors.add(:base, I18n.t("interest_test.errors.price_kept")) if will_save_change_to_price_cents? && answers.exists?
  end
end
