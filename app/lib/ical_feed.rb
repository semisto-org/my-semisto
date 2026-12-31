# Rendu iCalendar (RFC 5545) d'une liste de recordings — ISC-20 / ISC-55 / ISC-170.
#
# Trois sorties le demandent : le flux d'un calendrier de projet, le flux du hub,
# et « Ajouter à mon agenda… » sur UN événement (relevé sur la fiche d'événement
# du Basecamp de Michael, 2026-08-01). Les deux premières portaient chacune leur
# copie de `build_ics` et de `ical_escape` — deux implémentations à garder
# d'accord à distance, dont l'une avait déjà divergé sur le nom du calendrier.
#
# Sait rendre un `ScheduleEntry` (avec journée entière, fin, lieu, récurrence) et
# tout recordable daté par `due_on` (Todo, Card — ISC-132), rendu en journée
# entière préfixée d'une case à cocher.
class IcalFeed
  PRODID = "-//Terranova//Semisto//FR".freeze
  DOMAIN = "terranova.semisto.org".freeze

  def initialize(name:, recordings:)
    @name = name
    @recordings = recordings
  end

  def to_s
    lines = [ "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:#{PRODID}", "CALSCALE:GREGORIAN",
              "X-WR-CALNAME:#{self.class.escape(@name)}" ]
    @recordings.each { |r| lines.concat(event_lines(r)) }
    lines << "END:VCALENDAR"
    lines.join("\r\n")
  end

  # Les virgules, points-virgules et antislashs sont des séparateurs en RFC 5545 :
  # un lieu « Yvoir, Belgique » non échappé casse la ligne en deux champs.
  def self.escape(string)
    string.to_s.gsub(/([,;\\])/, '\\\\\1').gsub("\n", "\\n")
  end

  # Une durée RFC 5545, depuis un nombre de secondes AVANT le début (positif) ou
  # après (négatif). « -PT1H » = une heure avant ; « PT30M » = trente minutes
  # après. On descend jusqu'à la minute : aucun de nos rappels n'est plus fin.
  def self.duration(seconds_before)
    sign = seconds_before.negative? ? "" : "-"
    remainder = seconds_before.abs
    days = remainder / 86_400
    hours = (remainder % 86_400) / 3600
    minutes = (remainder % 3600) / 60

    body = +""
    body << "#{days}D" if days.positive?
    departure_time = +""
    departure_time << "#{hours}H" if hours.positive?
    departure_time << "#{minutes}M" if minutes.positive?
    body << "T#{departure_time}" if departure_time.present?
    body = "T0M" if body.empty?

    "#{sign}P#{body}"
  end

  # L'adresse de la fiche dans Terranova. `DOMAIN` ne convient PAS ici : c'est le
  # domaine des UID, gelé à dessein — le changer ferait apparaître les événements
  # en double dans les agendas déjà abonnés. L'hôte web vient de la configuration.
  def self.web_url(recording)
    host = Rails.application.config.action_mailer.default_url_options&.dig(:host)
    return nil if host.blank?

    Rails.application.routes.url_helpers.schedule_entry_url(
      recording, **Rails.application.config.action_mailer.default_url_options
    )
  rescue StandardError
    nil
  end

  private

  def event_lines(recording)
    recording.recordable_type == "ScheduleEntry" ? entry_lines(recording) : dated_lines(recording)
  end

  def entry_lines(recording)
    entry = recording.recordable
    return [] unless entry.starts_at

    # ISC-1044 (#1161) — UN ÉVÉNEMENT ANNULÉ SE DIT DEUX FOIS, et c'est
    # délibéré : `STATUS:CANCELLED` est la bonne réponse RFC 5545, mais les
    # clients abonnés la traitent de façon très inégale (certains barrent,
    # d'autres masquent, d'autres ignorent). Le préfixe « Annulé : » dans le
    # SUMMARY est la ceinture — il se lit dans TOUS les agendas. L'UID ne bouge
    # PAS : c'est lui qui fait que l'agenda déjà abonné MET À JOUR l'événement
    # au lieu d'en créer un second à côté de l'original.
    cancelled = entry.cancelled?
    title = cancelled ? I18n.t("schedule.ical_cancelled_prefix", title: recording.title) : recording.title
    lines = [ "BEGIN:VEVENT", "UID:terranova-#{recording.id}@#{DOMAIN}",
              "SUMMARY:#{self.class.escape(title)}" ]
    lines << "STATUS:CANCELLED" if cancelled
    if entry.all_day
      # DTEND est EXCLUSIF en journée entière : sans le +1, un événement d'un jour
      # disparaît de Google Calendar.
      lines << "DTSTART;VALUE=DATE:#{entry.starts_at.strftime('%Y%m%d')}"
      lines << "DTEND;VALUE=DATE:#{((entry.ends_at || entry.starts_at).to_date + 1).strftime('%Y%m%d')}"
    else
      lines << "DTSTART:#{utc(entry.starts_at)}"
      lines << "DTEND:#{utc(entry.ends_at || entry.starts_at + 3600)}"
    end
    lines << "LOCATION:#{self.class.escape(entry.location)}" if entry.location.present?
    lines << "RRULE:#{entry.rrule}" if entry.recurring? && entry.rrule.present?

    # #820 — un événement importé dans Google Agenda perdait son lien visio et
    # son chemin de retour vers Terranova. Les trois champs qui suivent existent
    # tous côté modèle depuis longtemps ; ils n'étaient simplement pas émis.
    description = description_for(entry)
    lines << "DESCRIPTION:#{self.class.escape(description)}" if description.present?
    if (url = self.class.web_url(recording))
      lines << "URL:#{url}"
    end
    lines.concat(alarm_lines(entry))

    lines << "END:VEVENT"
    lines
  end

  # Le lien visio EN PREMIÈRE LIGNE : c'est ce qu'on cherche quand la réunion
  # commence, et la plupart des agendas tronquent la description dans leur vue
  # compacte. Les notes suivent, en texte brut — un agenda tiers ne rend pas
  # notre HTML, et l'échappement RFC 5545 s'applique à du texte, pas à du balisage.
  def description_for(entry)
    chunks = []
    chunks << entry.meeting_url if entry.meeting_url.present?
    notes = entry.notes&.to_plain_text.to_s.strip
    chunks << notes if notes.present?
    chunks.join("\n\n")
  end

  # #820 — les VALARM sont RELATIVES, pas absolues, et c'est délibéré.
  #
  # `reminder_times` rend des INSTANTS. Les recopier tels quels donnerait des
  # alarmes qui ne se déclenchent qu'à la première occurrence : sur un événement
  # porteur d'une RRULE, toutes les suivantes seraient muettes. On émet donc le
  # DÉCALAGE par rapport au début, que l'agenda ré-applique à chaque occurrence.
  #
  # Un rappel POSTÉRIEUR au début (cas des journées entières, où le rappel de 9 h
  # tombe après un début à minuit) donne un décalage positif, que la RFC écrit
  # sans le signe moins.
  def alarm_lines(entry)
    return [] unless entry.starts_at
    # ISC-1044 (#1161) — AUCUNE alarme pour un événement annulé : un réveil à
    # 8 h pour une journée qui n'a pas lieu est exactement ce que l'annulation
    # doit faire taire, et c'est le seul rappel que Terranova ne contrôle plus
    # une fois l'agenda abonné.
    return [] if entry.cancelled?

    entry.reminder_times.filter_map do |instant|
      seconds = (entry.starts_at - instant).round
      next if seconds.zero?

      [ "BEGIN:VALARM", "ACTION:DISPLAY",
        "DESCRIPTION:#{self.class.escape(entry.recording&.title.to_s)}",
        "TRIGGER:#{self.class.duration(seconds)}",
        "END:VALARM" ]
    end.flatten
  end

  def dated_lines(recording)
    due = recording.recordable.due_on
    return [] unless due

    [ "BEGIN:VEVENT",
      "UID:terranova-#{recording.recordable_type.underscore}-#{recording.id}@#{DOMAIN}",
      "SUMMARY:#{self.class.escape("☑ #{recording.title}")}",
      "DTSTART;VALUE=DATE:#{due.strftime('%Y%m%d')}",
      "DTEND;VALUE=DATE:#{(due + 1).strftime('%Y%m%d')}",
      "END:VEVENT" ]
  end

  def utc(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")
end
