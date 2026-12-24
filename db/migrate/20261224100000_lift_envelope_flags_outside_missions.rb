# 2026-12-24 — Les heures d'une mission sont celles de ses Heroes pendant la
# mission (`MissionContributions`), et non toutes celles de son projet. Les
# signalements « au-delà du temps prévu » posés avec l'ancienne règle se lèvent
# quand la ligne n'est pas une heure de la mission, ou tient dans le temps prévu
# une fois les autres heures du projet retirées. Le contrôle nocturne ne le fait
# pas de lui-même : il ne lève jamais un signalement pour un changement de la
# mission (`Semos::Control#envelope_liftable?`). Les lignes levées sont créditées
# la nuit suivante, comme toute heure « Semos ».
class LiftEnvelopeFlagsOutsideMissions < ActiveRecord::Migration[8.1]
  def up
    SemosFlag.pending.where(kind: "mission_envelope").where.not(timesheet_id: nil).find_each do |flag|
      mission = Mission.find_by(id: flag.data["mission_id"])
      flag.update_columns(status: "lifted", updated_at: Time.current) if mission && within_envelope?(mission, flag)
    end
  end

  def down; end

  private

  def within_envelope?(mission, flag)
    sheets = mission.contributions.sheets
    sheet = sheets.find { _1.id == flag.timesheet_id }
    return true if sheet.nil?

    period = mission.envelope_period_for(sheet.worked_on)
    used = sheets.take(sheets.index(sheet) + 1).select { period.nil? || period.cover?(_1.worked_on) }.sum(&:hours)
    envelope = mission.envelope_for(sheet.user_id)
    envelope.nil? || used <= envelope
  end
end
