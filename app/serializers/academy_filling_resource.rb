# v2 : l'onglet Reporting › Remplissage de l'Academy
# (`GET /api/v1/my/academy/reporting/occupancy`), sérialisé depuis
# `Academio::FillRate`, le service que lit l'écran v1 `/academio/reporting`.
# « Est-ce que ça se remplit ? » : inscrits, places et présence, par type
# d'activité puis par date. Les taux sont des fractions (0.5 = 50 %) ou null
# quand ils n'existent pas (aucune place déclarée, aucune séance évaluable).
class AcademyFillingResource
  include Alba::Resource


  root_key :academy_filling

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:reporting) }

  attribute :totals do |r|
    t = r.totals
    { activities: t[:activities], registrants: t[:registrants], filling: t[:fill_rate], presence: t[:attendance_rate] }
  end

  attribute :groups do |r|
    r.groups.map do |g|
      type = g[:type]
      sub = g[:totals]
      {
        type: type && { id: type.id, name: type.name, color: type.color.presence },
        activities: sub[:activities],
        registrants: sub[:registrants],
        places: sub[:quota],
        filling: sub[:fill_rate],
        rows: g[:rows].map { |row| AcademyFillingResource.row(row) }
      }
    end
  end

  attribute(:links) { |_| { finances: AcademyActivitiesResource::V2[:finances] } }

  def self.row(row)
    project = row[:activity]
    {
      id: project.id,
      name: project.name,
      url: AcademyActivitiesResource.session_link(project),
      from: row[:starts_on]&.iso8601,
      until: row[:ends_on]&.iso8601,
      # La plage telle que la v1 l'écrit (AcademioHelper#academio_date_range).
      dates: ApplicationController.helpers.academio_date_range(row[:starts_on], row[:ends_on]),
      location: row[:location],
      canceled: row[:cancelled],
      registrants: row[:registrants],
      awaiting_deposit: row[:awaiting_deposit].to_i,
      places: row[:quota],
      filling: row[:fill_rate],
      class_sessions: row[:sessions],
      presence: row[:attendance_rate]
    }
  end
end
