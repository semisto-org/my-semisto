# 2026-11-04 — LA VIE D'UNE MISSION, chaque matin (Food Forest Heroes, étape 4).
#
#   le 25 du mois   → les Heroes d'une mission sans nouvelles du mois reçoivent
#                     un rappel (un mot et une photo suffisent) ;
#   six mois        → un Hero qui porte un rôle depuis six mois (ou depuis son
#                     dernier « Je continue ») reçoit la question, une fois ;
#   six semaines    → un Hero qui n'a rien pointé sur le projet de sa mission
#                     depuis six semaines : son référent (à défaut, les admins
#                     du hub) est invité à prendre de ses nouvelles. Jamais
#                     directement le Hero (avis de l'expert, 2026-11-03), et au
#                     plus une fois toutes les six semaines.
#
# Un Hero en pause ne reçoit rien, et ne compte pas comme absent.
class MissionLife
  REMINDER_DAY = 25
  QUIET_AFTER = 6.weeks

  Result = Data.define(:reminders, :renewals, :inactivity, :badges)

  def self.run!(on: Date.current) = new(on).run!

  def initialize(on)
    @on = on
  end

  def run!
    Result.new(reminders: monthly_reminders, renewals: renewals, inactivity: inactivity, badges: badges)
  end

  private

  attr_reader :on

  def live_heroes
    MissionAssignment.active.not_paused(on).joins(:mission)
                     .where(missions: { status: %w[open filled] })
                     .includes(:member, mission: :referent)
  end

  def monthly_reminders
    return 0 unless on.day == REMINDER_DAY
    updated = MissionUpdate.of_month(on).select(:mission_id)
    live_heroes.where.not(mission_id: updated).each { MissionMailer.monthly_reminder(_1).deliver_later }.size
  end

  def renewals
    live_heroes.where(renewal_asked_at: nil).select { _1.renewal_due?(on.end_of_day) }.each do |assignment|
      MissionMailer.renewal(assignment).deliver_later
      assignment.update_columns(renewal_asked_at: Time.current)
    end.size
  end

  def inactivity
    since = on - QUIET_AFTER
    live_heroes.where(started_on: ..since)
               .where("mission_assignments.inactivity_notified_at IS NULL OR mission_assignments.inactivity_notified_at < ?", since)
               .where.not(missions: { project_id: nil })
               .reject { |a| a.mission.ends_on && a.mission.ends_on < on }
               .select { |a| quiet?(a, since) }
               .each do |assignment|
                 MissionMailer.inactivity(assignment).deliver_later
                 assignment.update_columns(inactivity_notified_at: Time.current)
               end.size
  end

  # Étape 6 — les badges mérités se posent chaque matin (et à la visite du
  # parcours), pour qu'un badge gagné en silence ait sa date.
  def badges
    Member.where(id: MissionAssignment.where.not(engagement_accepted_at: nil).select(:member_id))
          .or(Member.where(id: Mission.where.not(proposed_at: nil).select(:created_by_id)))
          .find_each.sum { HeroJourney.new(_1, on: on).award_due!.size }
  end

  def quiet?(assignment, since)
    user = assignment.member.user
    return false unless user
    !Timesheet.where(id: Recording.active.where(recordable_type: "Timesheet", bucket_id: assignment.mission.project_id).select(:recordable_id))
              .where(user_id: user.id, worked_on: since..).exists?
  end
end
