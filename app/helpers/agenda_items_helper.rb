# ISC-811 (T2 Réunions) — libellés de durée de l'ordre du jour, dans la forme
# du mockup (« 45 min », « 2 h », « 2 h 30 ») : jamais de secondes, jamais de
# « 150 min » quand des heures se lisent mieux.
module AgendaItemsHelper
  def agenda_minutes(total)
    h, m = total.to_i.divmod(60)
    return "#{total} min" if h.zero?
    m.zero? ? "#{h} h" : format("%d h %02d", h, m)
  end

  # « 2 h 30 prévues (dont 45 min de pause) · sur 7 h » — le total recalculé
  # d'office, face à la durée de l'événement quand elle existe. L'accord de
  # « prévue(s) » suit l'unité affichée : 1 h 30 → « prévue », 2 h → « prévues »,
  # 45 min → « prévues ».
  def agenda_total_label(entry)
    total = entry.agenda_total_minutes
    agreement = total >= 60 ? total / 60 : total
    out = t("agenda.total.prevu", count: agreement, total: agenda_minutes(total))
    pause = entry.agenda_pause_minutes
    out += " " + t("agenda.total.dont_pause", pause: agenda_minutes(pause)) if pause.positive?
    event = entry.event_duration_minutes
    out += " · " + t("agenda.total.sur", event: agenda_minutes(event)) if event
    out
  end

  # T3 (ISC-828) — « 12 min / 30 min prévues » : le temps passé sur le point
  # courant, face à sa durée quand elle existe. Rendu serveur de l'état
  # initial ; meeting-clock recalcule ensuite au tick, même forme.
  def agenda_current_elapsed(entry, item)
    return "" if entry.current_agenda_item_since.blank?

    elapsed = agenda_minutes([ ((Time.current - entry.current_agenda_item_since) / 60).floor, 0 ].max)
    item.duration_minutes.present? ? t("agenda.point_temps", elapsed: elapsed, planned: agenda_minutes(item.duration_minutes)) : elapsed
  end

  # Retouche Michael (2026-09-21) : le TON de la pilule du point courant à
  # l'état initial — orange (`agenda-alerte`) à cinq minutes de la fin, rouge
  # (`agenda-depassement`) au dépassement ; meeting-clock le garde vrai au tick.
  def agenda_point_tone(entry, item)
    return "" if item.duration_minutes.blank? || entry.current_agenda_item_since.blank?

    elapsed = ((Time.current - entry.current_agenda_item_since) / 60).floor
    return "agenda-depassement" if elapsed > item.duration_minutes
    return "agenda-alerte" if elapsed >= [ item.duration_minutes - 5, 0 ].max
    ""
  end

  # Le point courant a-t-il DÉPASSÉ son temps prévu ? — le ton rouge (ISC-828,
  # rouge depuis la retouche du 2026-09-21).
  def agenda_point_overrun?(entry, item)
    item.duration_minutes.present? && entry.current_agenda_item_since.present? &&
      ((Time.current - entry.current_agenda_item_since) / 60).floor > item.duration_minutes
  end
end
