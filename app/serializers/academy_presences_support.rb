# Ce que partagent la matrice des présences et le Jour J (v2) : l'en-tête de la
# session, ses liens et la description d'une séance.
module AcademyPresencesSupport
  def self.session(page, lecture)
    list = page.list
    {
      id: list.id,
      nom: page.activity.name,
      url: "/app/academy/sessions/#{list.id}",
      presences_url: "/app/academy/sessions/#{list.id}/presences",
      jour_j_url: "/app/academy/sessions/#{list.id}/jour-j",
      bascule_url: "/api/v1/participant_lists/#{list.id}/attendance/toggle",
      lecture: lecture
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
