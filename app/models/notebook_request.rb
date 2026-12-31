# 2026-10-23 — Carnets, phase 2 : une DEMANDE de carnet sur un sujet. Un membre
# la pose dans My Semisto ; les autres membres du hub votent pour, et les plus
# demandées remontent. Les admins la marquent RÉALISÉE (par un carnet en ligne
# du hub, que la demande montre alors) ou la CLOSENT.
class NotebookRequest < ApplicationRecord
  self.table_name = "carnet_requests" # the column and table names stay as they were
  STATUSES = %w[open fulfilled closed].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member, optional: true # le demandeur (nil s'il a quitté Semisto)
  belongs_to :notebook, foreign_key: :carnet_id, optional: true # le carnet qui y répond
  has_many :votes, class_name: "NotebookRequestVote", inverse_of: :notebook_request, foreign_key: :carnet_request_id, dependent: :delete_all

  # Michael, 2026-10-23 — « pour tous les descriptifs, toujours, un éditeur wysiwyg ».
  has_rich_text :description

  normalizes :title, with: ->(t) { t.to_s.strip }

  validates :title, presence: true, length: { maximum: 200 }
  validates :status, inclusion: { in: STATUSES }
  validate :notebook_is_published_in_hub

  scope :unresolved, -> { where(status: "open") }
  scope :resolved, -> { where.not(status: "open") }
  # Les plus demandées d'abord, à égalité les plus anciennes (premières posées).
  scope :by_votes, -> {
    left_joins(:votes).group(:id)
      .select("carnet_requests.*, COUNT(carnet_request_votes.id) AS votes_tally")
      .order(Arel.sql("COUNT(carnet_request_votes.id) DESC"), :created_at, :id)
  }

  # Le demandeur vote d'office pour sa demande.
  after_create { votes.create!(member: member) if member }

  # Les demandes que voit un membre : celles des hubs où il adhère.
  def self.visible_to(member)
    return none unless member
    where(hub_id: member.member_enrollments.select(:hub_id))
  end

  def open? = status == "open"
  def fulfilled? = status == "fulfilled"
  def closed? = status == "closed"

  # Le compte de votes : celui du `by_votes` quand la ligne en vient, sinon une requête.
  def votes_count
    has_attribute?(:votes_tally) ? self[:votes_tally].to_i : votes.count
  end

  def voted_by?(member) = member && votes.exists?(member_id: member.id)

  # Voter, retirer son vote : sans effet sur une demande résolue.
  def vote!(member)
    return false unless open?
    votes.find_or_create_by!(member: member)
    true
  rescue ActiveRecord::RecordNotUnique
    true
  end

  def unvote!(member)
    return false unless open?
    votes.where(member: member).delete_all
    true
  end

  def fulfill!(notebook)
    update!(status: "fulfilled", notebook: notebook, resolved_at: Time.current)
  end

  def close!
    update!(status: "closed", notebook: nil, resolved_at: Time.current)
  end

  def reopen!
    update!(status: "open", notebook: nil, resolved_at: nil)
  end

  private

  def notebook_is_published_in_hub
    return unless fulfilled?
    errors.add(:notebook, :blank) and return unless notebook
    errors.add(:notebook, :not_online) unless notebook.hub_id == hub_id && notebook.published?
  end
end
