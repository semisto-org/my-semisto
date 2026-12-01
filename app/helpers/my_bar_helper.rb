# Redesign 2026-10-24 (PR 5) — la My Bar dit QUI tu es et OÙ tu en es : ton
# absence déclarée, la réunion qui approche (une boule sur « Agenda ») et la
# réunion qui approche. Le total pointé du jour est parti dans la modale
# (2026-10-28), ligne par ligne.
module MyBarHelper
  # Panneau « Agenda » (Michael 2026-10-28) : un événement du jour se lit
  # « Auj. 09:00 » — la date du jour n'apprend rien. Le jour se lit dans le
  # fuseau de l'app (Europe/Brussels), pas en UTC.
  def tray_event_when(entry, today = Date.current)
    starts = entry.starts_at.in_time_zone
    if starts.to_date == today
      entry.all_day ? t("ui.tray_event_today") : t("ui.tray_event_today_at", time: l(starts, format: "%H:%M"))
    else
      entry.all_day ? l(starts.to_date, format: "%-d %b") : l(starts, format: "%-d %b %H:%M")
    end
  end

  # Panneau « Agenda » (Michael 2026-11-11) : un événement du jour déjà
  # terminé reste dans la liste (on a peut-être encore à faire sur sa page)
  # mais se lit comme passé. Terminé = fin prévue derrière nous, ou réunion
  # marquée terminée. Sans heure de fin, on lui prête une heure ; un événement
  # « toute la journée » dure jusqu'à minuit, donc jamais passé dans le panneau.
  def tray_event_past?(entry, now = Time.current)
    return false if entry.all_day || entry.starts_at.blank?
    return true if entry.meeting_ended?

    (entry.ends_at.presence || entry.starts_at + 1.hour) < now
  end

  # La ligne sous le prénom : l'absence déclarée (#823) — « Absent·e jusqu'au
  # 2 nov. » — ou rien. 2026-10-28 (Michael) : le prochain rendez-vous ne s'y
  # affiche plus ; il allume la boule de l'onglet « Agenda »
  # (`my_bar_reunion_a_venir`).
  def my_bar_sous_titre(user, hub = Current.hub)
    return if user.blank?

    t("my_bar.absent_jusquau", date: l(user.away_until, format: "%-d %b")) if user.respond_to?(:away?) && user.away?
  end

  # 2026-10-28 (Michael) — LA BOULE SUR « AGENDA ». Une réunion d'aujourd'hui
  # l'allume dès le chargement de la page et jusqu'à 10 minutes après son
  # heure de début ; la plus proche donne son nom à l'infobulle. Lue dans les
  # fenêtres que le bouton « événement en cours » a DÉJÀ chargées
  # (`current_event_windows`, une requête mémorisée par page) : la My Bar
  # n'ajoute aucun aller-retour vers le calendrier (garde N+1 de
  # `current_event_button_test`).
  MY_BAR_REUNION_MARGE = 10.minutes

  def my_bar_reunion_a_venir(maintenant = Time.current)
    return unless respond_to?(:current_event_windows)

    current_event_windows
      .select { |f| f.starts_at.in_time_zone.to_date == maintenant.in_time_zone.to_date && maintenant < f.starts_at + MY_BAR_REUNION_MARGE }
      .min_by(&:starts_at)
  end
end
