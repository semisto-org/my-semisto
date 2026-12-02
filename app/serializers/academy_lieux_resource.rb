# v2 : Réglages › Lieux de l'Academy (`GET /api/v1/my/academy/settings/locations`),
# la liste de `::Academio::LocationsController#index`. L'ajout passe par la porte
# existante `POST /api/v1/academio/locations` ; la fiche complète (édition,
# suppression) reste l'écran v1.
class AcademyLieuxResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_locations

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:settings) }
  attribute(:lieux) { |h| h[:lieux].map { |l| self.class.lieu(l) } }

  def self.lieu(l)
    {
      id: l.id,
      nom: l.name,
      adresse: l.address.presence,
      # Des descriptions importées du legacy contiennent du HTML (v1 `strip_tags`).
      description: ActionController::Base.helpers.strip_tags(l.description.to_s).squish.presence,
      type: l.location_type.presence,
      capacite: l.capacity,
      hebergement: l.has_accommodation ? true : false,
      url: CHEMINS.edit_academio_location_path(l)
    }
  end
end
