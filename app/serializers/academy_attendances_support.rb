# Ce que partagent la matrice des présences et le Jour J (v2) : l'en-tête de la
# session, ses liens et la description d'une séance.
module AcademyAttendancesSupport
  def self.session(page, reading)
    list = page.list
    {
      id: list.id,
      nom: page.activity.name,
      url: "/app/academy/sessions/#{list.id}",
      attendances_url: "/app/academy/sessions/#{list.id}/attendance",
      day_of_url: "/app/academy/sessions/#{list.id}/day-of",
      toggle_url: "/api/v1/participant_lists/#{list.id}/attendance/toggle",
      lecture: reading
    }
  end

  # L'en-tête et les onglets de la session, les mêmes que sur la page
  # Inscrit·es (`AcademySessionResource`).
  def self.entete(page, reading)
    ps = page.page_session
    {
      session: AcademySessionResource.session(ps),
      onglets: AcademySessionResource.onglets(ps, reading),
      reglages: reading ? nil : "/app/academy/sessions/#{ps.list.id}/settings"
    }
  end

  def self.seance(page, rec)
    entry = rec.recordable
    {
      id: rec.id,
      debut: entry.starts_at.iso8601,
      fin: entry.ends_at&.iso8601,
      jour: entry.starts_at.to_date.iso8601,
      journee: entry.all_day,
      heure: (entry.all_day ? nil : I18n.l(entry.starts_at, format: "%H:%M")),
      lieu: page.lieu(rec)
    }
  end
end
