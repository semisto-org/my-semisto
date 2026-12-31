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

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:settings) }
  attribute(:lieu) do |f|
    l = f.lieu
    {
      id: l.id,
      nom: l.name,
      type: l.location_type.to_s,
      adresse: l.address.to_s,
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
  attribute(:types) { |f| f.types.map { |t| { id: t.id, nom: t.name, couleur: t.color } } }
  attribute(:sessions_rattachees) { |f| f.sessions_rattachees }
end
