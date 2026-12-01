# Semos (epic #826, D7, ISC-1610) — le courrier du groupe de pilotage : ce que
# le contrôle nocturne a signalé dans le hub, à relire dans Finances › Semos.
class SemosMailer < ApplicationMailer
  def flags_to_review(user:, hub:, flag_ids:)
    @hub = hub
    @flags = SemosFlag.where(id: flag_ids).includes(:user, timesheet: { recording: :bucket }).order(:worked_on, :id).to_a
    return if @flags.empty? || user.email_address.blank?
    @url = financio_semos_url(anchor: "semos-flags")

    mail to: user.email_address, subject: t("semos.flags.mailer.to_review.subject", count: @flags.size, hub: hub.name)
  end
end
