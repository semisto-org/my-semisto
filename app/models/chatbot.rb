# An inbound webhook integration that posts into a project Campfire (issue #49).
#
# A Chatbot is NOT a Recording — the Chat lives off-spine (ISA, couches B&C
# verrouillées 2026-06-21: "Chat/Ping = tables propres hors spine"). It hangs
# off a single Campfire and reaches its hub structurally through that campfire's
# recording → bucket (Project) → hub. Hub isolation is therefore inherited, not
# re-enforced: a token resolves to exactly one chatbot, hence exactly one hub.
#
# Authentication is by `token`: a non-guessable secret embedded in the inbound
# URL (POST /chatbots/:token/lines). An inactive or unknown token is refused.
class Chatbot < ApplicationRecord
  belongs_to :campfire
  has_many :lines, class_name: "CampfireLine", dependent: :nullify

  has_secure_token :token, length: 36

  validates :name, presence: true
  validates :service, presence: true
  validates :token, presence: true, uniqueness: true

  scope :active, -> { where(active: true) }

  # Reach the owning hub through the off-spine campfire → recording → bucket.
  def hub = campfire.bucket&.hub

  # Resolve an *active* chatbot from an inbound URL token, or nil. Inactive and
  # unknown tokens both resolve to nil so the endpoint can answer a flat 404 —
  # no leak of whether the token ever existed. A bot whose room is in the trash
  # is not live either: a trashed room takes no new lines.
  def self.live(token)
    active.joins(campfire: :recording).where.not(recordings: { status: "trashed" }).find_by(token: token)
  end

  # Post a line into THIS chatbot's campfire, authored by the chatbot (never a
  # User). Returns the created CampfireLine. The only write a token can perform.
  def post_line(body)
    campfire.lines.create!(chatbot: self, creator: nil, body: body)
  end

  # Rendered by the shared avatar partial (same surface as User#display_name).
  def display_name = name

  # Distinguish a chatbot author from a human in views without type checks.
  def chatbot? = true
end
