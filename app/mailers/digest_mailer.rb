class DigestMailer < ApplicationMailer
  # Les liens du mail pointent le MÊME endroit que ceux de l'écran :
  # `everything_item_url` sait quel chemin profond mène à chaque type, et
  # `recordable_label` le nomme comme la recherche le nomme.
  helper EverythingHelper
  helper SearchHelper
  helper DigestMailHelper

  # #803 — le résumé de la veille : ce qui s'est passé dans les projets visibles,
  # groupé par hub puis par projet, les projets étoilés en tête. Les notifications
  # non lues restent en second rideau (« ce qui t'attend »), elles ne décident plus
  # de l'envoi.
  #
  # Boucle « emails utiles » (2026-09-27) — les pings et salons en attente passent
  # EN TÊTE du mail et peuvent le déclencher à eux seuls (`DailyDigest#empty?`).
  def daily(user, day: nil)
    @user = user
    @digest = DailyDigest.new(user: user, day: day)
    return if @digest.empty?

    all = @digest.unread_notifications
    @notifications = all.first(DailyDigest::NOTIFICATIONS_MAX)
    @notifications_extra = all.size - @notifications.size + @digest.older_unread_count
    mail(to: user.email_address, subject: topic)
  end

  private

  # Le sujet dit d'abord ce qui attend une réponse, puis ce qui a bougé — l'ordre
  # du mail. Sans discussion en attente, il reste celui de #803.
  def topic
    waits = @digest.waiting_count
    moved = @digest.touched_count
    return t("mailers.digest.subject", count: moved) if waits.zero?

    parts = [ t("mailers.digest.subject_waiting", count: waits) ]
    parts << t("mailers.digest.subject_moved", count: moved) if moved.positive?
    "#{I18n.t("app.name")} : #{parts.join(' · ')}"
  end
end
