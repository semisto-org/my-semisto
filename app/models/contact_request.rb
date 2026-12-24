# A request that came in to the collective (Michael, 2026-12-24, CRM lot 2):
# someone who wants a training, plants, a planting with volunteers… followed
# from the first contact to the offer won, lost or left without follow-up.
#
# Design Labs requests stay in Terranova (decision of 2026-12-24): their pole
# is not offered here.
#
# « À relancer » (decision of 2026-12-24): an offer sent without news for
# FOLLOW_UP_DAYS, or whose postponed date has come, waits for its owner to call
# or write. The owner is told once (`ContactRequestFollowUpJob`); nothing ever
# goes to the client by itself.
class ContactRequest < ApplicationRecord
  STATUSES = %w[new first_contact offer_sent won lost dropped].freeze
  OPEN = %w[new first_contact offer_sent].freeze
  CLOSED = %w[won lost dropped].freeze
  ORIGINS = %w[email phone website event semisto_day word_of_mouth other].freeze
  FOLLOW_UP_DAYS = 14
  POSTPONE_DAYS = [ 3, 7, 14, 30 ].freeze
  EXCLUDED_POLES = %w[design_lab design].freeze

  belongs_to :hub
  belongs_to :contact
  belongs_to :pole, optional: true
  belongs_to :owner, class_name: "User", optional: true
  belongs_to :creator, class_name: "User", optional: true
  has_many :interests, class_name: "ContactRequestInterest", dependent: :delete_all
  has_many :interested_users, through: :interests, source: :user
  has_many :interactions, class_name: "ContactInteraction", dependent: :nullify

  normalizes :title, with: ->(value) { value.to_s.squish }
  normalizes :loss_reason, with: ->(value) { value.to_s.squish.presence }

  validates :title, presence: true, length: { maximum: 160 }
  validates :status, inclusion: { in: STATUSES }
  validates :origin, inclusion: { in: ORIGINS }
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :loss_reason, length: { maximum: 200 }
  validate :same_hub
  validate :pole_offered

  before_save :date_the_steps

  scope :open, -> { where(status: OPEN) }
  scope :won, -> { where(status: "won") }
  scope :lost_or_dropped, -> { where(status: %w[lost dropped]) }

  # The offers that wait for a call or an email, on `day`.
  scope :to_follow_up, lambda { |day = Date.current|
    limit = (day - FOLLOW_UP_DAYS).end_of_day
    where(status: "offer_sent").where(
      "(contact_requests.follow_up_on IS NOT NULL AND contact_requests.follow_up_on <= :day) OR " \
      "(contact_requests.follow_up_on IS NULL AND COALESCE(contact_requests.news_at, contact_requests.offer_sent_at, contact_requests.updated_at) <= :limit)",
      day: day, limit: limit
    )
  }

  def self.offered_poles(hub)
    hub.poles.where(enabled: true).where("poles.canonical_key IS NULL OR poles.canonical_key NOT IN (?)", EXCLUDED_POLES).order(:position, :id)
  end

  def open? = OPEN.include?(status)
  def closed? = CLOSED.include?(status)

  # Since the last news: the offer, the follow-up noted, whatever came last.
  def last_news_at = news_at || offer_sent_at || updated_at

  def days_without_news(day = Date.current) = (day - last_news_at.to_date).to_i

  def follow_up_due?(day = Date.current)
    return false unless status == "offer_sent"

    follow_up_on ? follow_up_on <= day : days_without_news(day) >= FOLLOW_UP_DAYS
  end

  # « Noter la relance »: what was said goes to the contact's feed, and the
  # delay starts again.
  def follow_up!(by:, body:, kind: "call")
    transaction do
      interaction = contact.interactions.create!(author: by, kind: kind, occurred_at: Time.current, body: body, contact_request: self)
      update!(news_at: Time.current, follow_up_on: nil, reminded_at: nil)
      interaction
    end
  end

  # « Reporter »: back in « À relancer » on that day.
  def postpone!(days)
    update!(follow_up_on: Date.current + days.to_i, reminded_at: nil)
  end

  def interested?(user) = interests.exists?(user: user)

  def toggle_interest!(user)
    interest = interests.find_by(user: user)
    interest ? interest.destroy! : interests.create!(user: user)
    !interest
  end

  # The first call, meeting, email or visit: the clock of « délai avant le premier contact ».
  def first_contact!(at)
    return if at.blank? || (first_contact_at && first_contact_at <= at)

    update_column(:first_contact_at, [ at, created_at ].compact.max)
  end

  def days_to_first_contact
    first_contact_at && ((first_contact_at - created_at) / 1.day).floor.clamp(0..)
  end

  private

  def date_the_steps
    self.first_contact_at ||= Time.current if status_changed? && status != "new"
    if status_changed? && status == "offer_sent"
      self.offer_sent_at ||= Time.current
      self.news_at = Time.current
      self.reminded_at = nil
    end
    if status_changed?
      self.closed_at = CLOSED.include?(status) ? (closed_at || Time.current) : nil
      self.loss_reason = nil unless status == "lost"
    end
  end

  def same_hub
    errors.add(:contact, :invalid) if contact && contact.hub_id != hub_id
    errors.add(:pole, :invalid) if pole && pole.hub_id != hub_id
  end

  def pole_offered
    errors.add(:pole, :invalid) if pole && EXCLUDED_POLES.include?(pole.canonical_key)
  end
end
