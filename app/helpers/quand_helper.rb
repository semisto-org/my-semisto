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

  def quand_texte(moment, maintenant = Time.current)
    ecart = maintenant - moment
    jour = moment.to_date
    aujourdhui = maintenant.to_date

    if ecart >= 0 && ecart < 60 then t("quand.instant")
    elsif ecart >= 0 && ecart < 3600 then t("quand.minutes", n: (ecart / 60).floor)
    elsif jour == aujourdhui && ecart >= 0 then t("quand.heures", n: (ecart / 3600).floor)
    elsif jour == aujourdhui - 1 then t("quand.hier", heure: quand_heure(moment))
    elsif ecart.positive? && jour > aujourdhui - 7 then I18n.l(jour, format: "%A")
    elsif jour.year == aujourdhui.year then I18n.l(jour, format: "%-d %b")
    else I18n.l(jour, format: "%-d %b %Y")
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
  def duree(heures)
    minutes = (heures.to_d * 60).round
    h, m = minutes.divmod(60)
    return "#{m} min" if h.zero?
    m.zero? ? "#{h} h" : format("%d h %02d", h, m)
  end

  private

  def quand_fuseau
    (defined?(Current) && Current.respond_to?(:hub) && Current.hub&.timezone.presence) || Time.zone
  end
end
