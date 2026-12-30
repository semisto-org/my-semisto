# Redesign 2026-10-24 (PR 3) — UNE façon de dire « quand » dans toute l'app.
#
#   à l'instant · il y a 12 min · il y a 2 h · hier à 16 h 42 · mardi ·
#   12 oct. · 12 oct. 2025
#
# Le relatif se lit sans calcul ; passé une semaine, la date reprend la main.
# La date complète est toujours dans le `title` (« vendredi 23 octobre 2026 à
# 9 h 18 ») et dans `datetime`. Calculé depuis `maintenant`, jamais depuis la
# requête : la même ligne est rendue hors requête par la diffusion Turbo.
module QuandHelper
  def quand(moment, maintenant: Time.current)
    return "" if moment.blank?

    zone = quand_fuseau
    moment = moment.in_time_zone(zone)
    maintenant = maintenant.in_time_zone(zone)
    tag.time(quand_texte(moment, maintenant), datetime: moment.iso8601, title: quand_long(moment))
  end

  def quand_texte(moment, now = Time.current)
    gap = now - moment
    day = moment.to_date
    today = now.to_date

    if gap >= 0 && gap < 60 then t("quand.instant")
    elsif gap >= 0 && gap < 3600 then t("quand.minutes", n: (gap / 60).floor)
    elsif day == today && gap >= 0 then t("quand.heures", n: (gap / 3600).floor)
    elsif day == today - 1 then t("quand.hier", heure: quand_heure(moment))
    elsif gap.positive? && day > today - 7 then I18n.l(day, format: "%A")
    elsif day.year == today.year then I18n.l(day, format: "%-d %b")
    else I18n.l(day, format: "%-d %b %Y")
    end
  end

  # « 9 h 18 », « 16 h » — l'heure française, sans « :00 ».
  def quand_heure(moment)
    moment.min.zero? ? "#{moment.hour} h" : format("%d h %02d", moment.hour, moment.min)
  end

  def quand_long(moment)
    "#{I18n.l(moment.to_date, format: "%A %-d %B %Y")} #{t("quand.a")} #{quand_heure(moment)}"
  end

  # « 2 h 15 », « 45 min », « 3 h ». Les heures arrivent en décimal (Timesheet#hours).
  def duree(hours)
    minutes = (hours.to_d * 60).round
    h, m = minutes.divmod(60)
    return "#{m} min" if h.zero?
    m.zero? ? "#{h} h" : format("%d h %02d", h, m)
  end

  private

  def quand_fuseau
    (defined?(Current) && Current.respond_to?(:hub) && Current.hub&.timezone.presence) || Time.zone
  end
end
