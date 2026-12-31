# v2 : Réglages › Lieux de l'Academy (`GET /api/v1/my/academy/settings/locations`),
# la liste de `::Academio::LocationsController#index`. L'ajout passe par la porte
# existante `POST /api/v1/academio/locations` ; la fiche d'un lieu (édition,
# suppression) est l'écran v2 `/app/academy/directory/venues/:id/edit`.
class AcademyPlacesResource
  include Alba::Resource

  root_key :academy_locations

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:settings) }
  attribute(:locations) { |h| h[:locations].map { |l| self.class.location(l) } }

  def self.location(l)
    {
      id: l.id,
      name: l.name,
      address: l.address.presence,
      # Des descriptions importées du legacy contiennent du HTML (v1 `strip_tags`).
      description: ActionController::Base.helpers.strip_tags(l.description.to_s).squish.presence,
      type: l.location_type.presence,
      capacity: l.capacity,
      accommodation: l.has_accommodation ? true : false,
      url: "/app/academy/directory/venues/#{l.id}"
    }
  end
end
