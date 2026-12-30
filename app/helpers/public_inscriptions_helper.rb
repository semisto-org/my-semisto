# La date d'une séance sur la page publique d'inscription.
#
# 2026-11-04 : une séance sur PLUSIEURS JOURS (une immersion de deux jours)
# n'affichait que son premier jour, « Vendredi 21 mai 2027, 9h30 – 17h00 », ce qui
# laissait croire au futur inscrit à une seule journée. Elle dit désormais la
# plage complète : « Du vendredi 21 mai à 9h30 au samedi 22 mai 2027 à 17h ».
module PublicInscriptionsHelper
  def inscription_seance_when(class_session)
    starts = class_session.starts_at
    last_day = inscription_seance_last_day(class_session)
    first = l(starts, format: "%A %-d %B %Y")

    if last_day.nil? || last_day <= starts.to_date
      hours = class_session.all_day? ? "" : ", #{starts.strftime("%-Hh%M")}#{" – #{class_session.ends_at.strftime("%-Hh%M")}" if class_session.ends_at.present?}"
      return safe_join([ tag.span(first.capitalize, class: "font-medium"), hours ])
    end

    # Même année : l'année ne se dit qu'une fois, à la fin (Michael, 2026-11-04) :
    # « Du vendredi 21 mai à 9h30 au samedi 22 mai 2027 à 17h ».
    first = l(starts, format: "%A %-d %B") if starts.year == last_day.year
    last = l(last_day, format: "%A %-d %B %Y")
    if class_session.all_day?
      t("public.inscription.seance_range_all_day", from: first, to: last)
    else
      t("public.inscription.seance_range", from: first, from_time: inscription_heure(starts),
                                             to: last, to_time: inscription_heure(class_session.ends_at))
    end
  end

  private

  # « 9h30 », mais « 17h » plutôt que « 17h00 ».
  def inscription_heure(time)
    time.min.zero? ? time.strftime("%-Hh") : time.strftime("%-Hh%M")
  end

  # Le dernier JOUR de la séance. Une journée entière finit souvent à minuit
  # le lendemain (fin exclusive) : ce minuit-là n'est pas un jour de plus.
  def inscription_seance_last_day(class_session)
    ends = class_session.ends_at
    return nil if ends.nil?
    return (ends - 1.second).to_date if class_session.all_day? && ends == ends.beginning_of_day

    ends.to_date
  end
end
