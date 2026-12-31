# #1379 — les phrases du calendrier du HUB : la date d'une bulle, le repli des
# jours vides de l'agenda, l'en-tête de semaine. (Le libellé des pastilles de
# pôle n'est plus d'ici depuis #1382 : c'est `Pole#label`, posé par le
# contrôleur dans `@pole_labels`.)
#
# Tout est en français via I18n (`date.*` de rails-i18n, `ui.cal_hub_*`). Ces
# helpers ne décident de rien sur les données : la fiche d'un événement
# (couleur, qui organise, « à moi ») vient de `CalendarController#event_card`.
module CalendarHubHelper
  # ISC-1465 — « mercredi 9 septembre · 09:00 », « mercredi 9 septembre ·
  # toute la journée », « Du samedi 12 au lundi 14 septembre ». Weekdays stay
  # lowercase in French; only the sentence opener « Du » is capitalised.
  def cal_hub_when(entry)
    start = entry.starts_at.to_date
    finish   = (entry.ends_at || entry.starts_at).to_date
    if finish > start
      de = start.month == finish.month ? l(start, format: "%A %-d") : l(start, format: "%A %-d %B")
      return t("ui.cal_hub_from_to", from: de, to: l(finish, format: "%A %-d %B"))
    end

    day = l(start, format: "%A %-d %B")
    hour = entry.all_day ? t("ui.cal_hub_all_day") : entry.starts_at.strftime("%H:%M")
    "#{day} · #{hour}"
  end

  # ISC-1468 — « mar. 1 · rien de prévu » (un jour), « 23 – 24 sept. · rien de
  # prévu » (plusieurs). La fenêtre de l'agenda est un mois : les bornes d'une
  # plage vide partagent donc toujours leur mois.
  def cal_hub_empty_run(days)
    label = if days.size == 1
      # rails-i18n abrège « lun » sans point ; la maquette écrit « mar. 1 ».
      "#{l(days.first, format: '%a').delete_suffix('.')}. #{days.first.day}"
    else
      "#{days.first.day} – #{l(days.last, format: '%-d %b')}"
    end
    t("ui.cal_hub_nothing_run", days: label)
  end

  # ISC-1468 — « Semaine du 7 septembre » (le lundi de la semaine).
  def cal_hub_week_label(monday)
    t("ui.cal_hub_week_of", date: l(monday, format: "%-d %B"))
  end

  # Les en-têtes de colonnes, lundi d'abord : « lun », « mar »… (rails-i18n
  # rend « lun. » ; la grille les veut sans point — les capitales « LUN »
  # viennent du CSS `uppercase`, le texte reste en minuscules).
  def cal_hub_weekday_labels
    names = t("date.abbr_day_names")
    (names.drop(1) + names.first(1)).map { |n| n.delete_suffix(".") }
  end
end
