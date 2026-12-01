# 2026-11-04 — LE HERO DU MOIS d'un hub (Food Forest Heroes, étape 8).
#
#   month       — le mois jugé (le mois écoulé, vu depuis `on`) ;
#   open?       — on vote du 1er au 7 ;
#   candidates  — ceux qui ont semé ce mois-là sur une mission du hub : une
#                 heure « Semos » sur le projet d'une mission, ou une nouvelle ;
#   winners     — les plus nombreuses voix, ex aequo compris, lisibles dès le 8.
class HeroOfTheMonth
  VOTE_DAYS = 1..7

  attr_reader :hub, :month

  def initialize(hub, on: Date.current)
    @hub = hub
    @on = on
    @month = (on - 1.month).beginning_of_month
  end

  def open? = VOTE_DAYS.cover?(@on.day)
  def votes = HeroMonthVote.where(hub: hub, month: month)
  def vote_of(member) = votes.find_by(voter: member)

  def candidates
    @candidates ||= begin
      range = month..month.end_of_month
      missions = Mission.where(hub: hub)
      ids = MissionUpdate.where(mission: missions, created_at: range.first.beginning_of_day..range.last.end_of_day).pluck(:author_id)
      project_ids = missions.where.not(project_id: nil).pluck(:project_id)
      if project_ids.any?
        sheet_ids = Recording.active.where(recordable_type: "Timesheet", bucket_id: project_ids).select(:recordable_id)
        user_ids = Timesheet.where(id: sheet_ids, billable: false, worked_on: range).distinct.pluck(:user_id)
        ids += User.where(id: user_ids).pluck(:member_id)
      end
      Member.where(id: ids.compact.uniq).order(:name).to_a
    end
  end

  def winners
    return [] if open?
    counts = votes.group(:candidate_id).count
    return [] if counts.empty?
    top = counts.values.max
    Member.where(id: counts.select { |_, c| c == top }.keys).order(:name).to_a
  end

  def vote!(voter, candidate)
    raise ActiveRecord::RecordInvalid.new(HeroMonthVote.new) unless open? && candidates.include?(candidate)
    vote = votes.find_or_initialize_by(voter: voter)
    vote.update!(candidate: candidate)
    vote
  end
end
