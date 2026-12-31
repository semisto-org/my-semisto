# Ce que partagent la matrice des présences et le Jour J (v2) : l'en-tête de la
# session, ses liens et la description d'une séance.
module AcademyAttendancesSupport
  def self.session(page, reading)
    list = page.list
    {
      id: list.id,
      name: page.activity.name,
      url: "/app/academy/sessions/#{list.id}",
      attendances_url: "/app/academy/sessions/#{list.id}/attendance",
      day_of_url: "/app/academy/sessions/#{list.id}/day-of",
      toggle_url: "/api/v1/participant_lists/#{list.id}/attendance/toggle",
      reading: reading
    }
  end

  # L'en-tête et les onglets de la session, les mêmes que sur la page
  # Inscrit·es (`AcademySessionResource`).
  def self.header(page, reading)
    ps = page.page_session
    {
      session: AcademySessionResource.session(ps),
      tabs: AcademySessionResource.tabs(ps, reading),
      settings: reading ? nil : "/app/academy/sessions/#{ps.list.id}/settings"
    }
  end

  def self.class_session(page, rec)
    entry = rec.recordable
    {
      id: rec.id,
      start: entry.starts_at.iso8601,
      finish: entry.ends_at&.iso8601,
      day: entry.starts_at.to_date.iso8601,
      all_day: entry.all_day,
      hour: (entry.all_day ? nil : I18n.l(entry.starts_at, format: "%H:%M")),
      location: page.location(rec)
    }
  end
end
