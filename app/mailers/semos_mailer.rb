# Semos (epic #826, D7, ISC-1610) — le courrier du groupe de pilotage : ce que
# le contrôle nocturne a signalé dans le hub, à relire dans Finances › Semos.
class SemosMailer < ApplicationMailer
  #
  # `fallback:` : personne d'autre que la personne concernée n'a le droit
  # Finances, le courrier va aux admins du hub. Il leur dit de confier ce droit,
  # et mène aux réglages des personnes plutôt qu'à un écran qu'ils n'ouvrent pas.
  def flags_to_review(user:, hub:, flag_ids:, fallback: false)
    @hub = hub
    @fallback = fallback
    @flags = SemosFlag.where(id: flag_ids).includes(:user, timesheet: { recording: :bucket }).order(:worked_on, :id).to_a
    return if @flags.empty? || user.email_address.blank?
    @url = fallback ? hub_settings_people_url : financio_semos_url(anchor: "semos-flags")

    mail to: user.email_address, subject: t("semos.flags.mailer.to_review.subject", count: @flags.size, hub: hub.name)
  end
end
