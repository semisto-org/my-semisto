# v2 : la fiche d'un lieu de formation (`GET /api/v1/my/academy/settings/locations/:id`),
# ce que l'écran v1 `/academio/locations/:id/edit` pré-remplit : le nom, le type
# de lieu, l'adresse, la capacité, le pays, l'hébergement, les coordonnées, le
# site web, les types d'activité adaptés (parmi ceux du hub), les notes et la
# galerie, plus le décompte des sessions que la suppression détacherait.
#
# L'écran écrit par les portes existantes : `PATCH` et `DELETE
# /api/v1/academio/locations/:id` (TrainingLocation::EDITABLE_ATTRIBUTES).
class AcademyVenueResource
  include Alba::Resource

  root_key :academy_location

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:settings) }
  attribute(:location) do |f|
    l = f.location
    {
      id: l.id,
      name: l.name,
      type: l.location_type.to_s,
      address: l.address.to_s,
      capacity: l.capacity,
      pays: l.country.to_s,
      accommodation: l.has_accommodation ? true : false,
      latitude: l.latitude&.to_s,
      longitude: l.longitude&.to_s,
      site_web: l.website_url.to_s,
      description: l.description.to_s,
      gallery: l.photo_gallery,
      # Les types du hub seulement : un id resté d'un type supprimé ne revient pas.
      compatible_types: f.types.map(&:id) & l.compatible_training_type_ids
    }
  end
  attribute(:types) { |f| f.types.map { |t| { id: t.id, name: t.name, color: t.color } } }
  attribute(:attached_sessions) { |f| f.attached_sessions }
end
