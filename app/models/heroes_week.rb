# 2026-11-04 — LE RENDEZ-VOUS DE LA SEMAINE (Food Forest Heroes, étape 8) :
# ce qui s'est passé ces sept derniers jours dans les missions des hubs d'un
# membre, et le défi collectif du mois. Lu sur la page des missions et dans
# l'e-mail du lundi.
#
# LE FIL : nouvelles, mercis, nouveaux Heroes, relais, missions accomplies,
# idées proposées. LE DÉFI : les heures données ensemble ce mois-ci, avec pour
# cible un peu plus que le mois dernier (10 % de plus, 10 h au moins). Aucun
# geste d'admin.
class HeroesWeek
  Item = Data.define(:kind, :at, :mission, :member, :other, :text)
  LIMIT = 12
  MIN_TARGET = 10

  def initialize(hub_ids, on: Date.current)
    @hub_ids = Array(hub_ids)
    @on = on
  end

  def missions = Mission.where(hub_id: @hub_ids)
  def since = (@on - 6.days).beginning_of_day

  def items
    @items ||= begin
      list = []
      MissionUpdate.where(mission: missions.publicly_visible, created_at: since..).includes(:mission, :author, :rich_text_body).each do |u|
        list << Item.new(kind: "update", at: u.created_at, mission: u.mission, member: u.author, other: nil, text: u.body.to_plain_text.squish.truncate(160))
      end
      MissionThank.where(mission: missions, created_at: since..).includes(:mission, :from_member, :to_member).each do |t|
        list << Item.new(kind: "thanks", at: t.created_at, mission: t.mission, member: t.from_member, other: t.to_member, text: t.note)
      end
      MissionAssignment.where(mission: missions, engagement_accepted_at: since..).includes(:mission, :member).each do |a|
        list << Item.new(kind: "hero", at: a.engagement_accepted_at, mission: a.mission, member: a.member, other: nil, text: nil)
      end
      MissionAssignment.where(mission: missions, ended_at: since.., end_kind: %w[handover removed]).includes(:mission, :member).each do |a|
        list << Item.new(kind: "handover", at: a.ended_at, mission: a.mission, member: a.member, other: nil, text: nil)
      end
      missions.where(status: "completed", completed_at: since..).each do |m|
        list << Item.new(kind: "completed", at: m.completed_at, mission: m, member: nil, other: nil, text: nil)
      end
      missions.where(status: "proposed", proposed_at: since..).includes(:created_by).each do |m|
        list << Item.new(kind: "proposal", at: m.proposed_at, mission: m, member: m.created_by, other: nil, text: nil)
      end
      list.sort_by { -_1.at.to_f }.first(LIMIT)
    end
  end

  def hours_this_month = hours_in(@on.beginning_of_month..@on)
  def hours_last_month = hours_in((@on - 1.month).beginning_of_month..(@on - 1.month).end_of_month)
  def target = [ (hours_last_month * 1.1).ceil, MIN_TARGET ].max
  def percent = [ (hours_this_month / target * 100).round, 100 ].min

  private

  def hours_in(range)
    project_ids = missions.where.not(project_id: nil).pluck(:project_id)
    return 0 if project_ids.empty?
    sheet_ids = Recording.active.where(recordable_type: "Timesheet", bucket_id: project_ids).select(:recordable_id)
    Timesheet.where(id: sheet_ids, billable: false, worked_on: range).sum(:hours).to_f
  end
end
