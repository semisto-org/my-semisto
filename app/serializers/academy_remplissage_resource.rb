# v2 : l'onglet Reporting › Remplissage de l'Academy
# (`GET /api/v1/my/academy/reporting/remplissage`), sérialisé depuis
# `Academio::Remplissage`, le service que lit l'écran v1 `/academio/reporting`.
# « Est-ce que ça se remplit ? » : inscrits, places et présence, par type
# d'activité puis par date. Les taux sont des fractions (0.5 = 50 %) ou null
# quand ils n'existent pas (aucune place déclarée, aucune séance évaluable).
class AcademyRemplissageResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_remplissage

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:reporting) }

  attribute :totaux do |r|
    t = r.totals
    { activites: t[:activities], inscrits: t[:inscrits], remplissage: t[:fill_rate], presence: t[:attendance_rate] }
  end

  attribute :groupes do |r|
    r.groups.map do |g|
      type = g[:type]
      sub = g[:totals]
      {
        type: type && { id: type.id, nom: type.name, couleur: type.color.presence },
        activites: sub[:activities],
        inscrits: sub[:inscrits],
        places: sub[:quota],
        remplissage: sub[:fill_rate],
        lignes: g[:rows].map { |row| AcademyRemplissageResource.ligne(row) }
      }
    end
  end

  attribute(:liens) { |_| { finances: AcademyActivitiesResource::V2[:finances] } }

  def self.ligne(row)
    projet = row[:activity]
    {
      id: projet.id,
      nom: projet.name,
      url: AcademyActivitiesResource.lien_session(projet),
      du: row[:starts_on]&.iso8601,
      au: row[:ends_on]&.iso8601,
      # La plage telle que la v1 l'écrit (AcademioHelper#academio_date_range).
      dates: ApplicationController.helpers.academio_date_range(row[:starts_on], row[:ends_on]),
      lieu: row[:location],
      annulee: row[:cancelled],
      inscrits: row[:inscrits],
      en_attente_acompte: row[:awaiting_deposit].to_i,
      places: row[:quota],
      remplissage: row[:fill_rate],
      seances: row[:sessions],
      presence: row[:attendance_rate]
    }
  end
end
