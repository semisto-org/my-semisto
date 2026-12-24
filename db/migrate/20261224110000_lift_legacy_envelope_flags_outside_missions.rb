# 2026-12-24 — Suite de `LiftEnvelopeFlagsOutsideMissions` : les signalements
# d'avant #206 ne portent pas `mission_id`, elle les a laissés en attente. Même
# règle, la mission se retrouve par son titre et le projet de la ligne.
class LiftLegacyEnvelopeFlagsOutsideMissions < ActiveRecord::Migration[8.1]
  def up
    SemosFlag.pending.where(kind: "mission_envelope").where.not(timesheet_id: nil).find_each do |flag|
      mission = mission_of(flag)
      flag.update_columns(status: "lifted", updated_at: Time.current) if mission && within_envelope?(mission, flag)
    end
  end

  def down; end

  private

  # Sans `mission_id` : la mission que le signalement nomme, sur le projet de la
  # ligne. Rien ne se lève si elle n'est pas unique.
  def mission_of(flag)
    return Mission.find_by(id: flag.data["mission_id"]) if flag.data["mission_id"]

    found = Mission.where(hub_id: flag.hub_id, title: flag.data["mission"], project_id: flag.timesheet&.recording&.bucket_id).to_a
    found.first if found.one?
  end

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
