# Places the venues of a hub that have an address and no point on the map
# (Michael, 2026-12-30). One request per second at most, never two geocoding
# jobs at once: the rule of Nominatim, shared with `MemberGeocodeJob`.
class VenueGeocodeJob < ApplicationJob
  queue_as :default

  limits_concurrency key: ->(*) { "nominatim" }, group: "Nominatim", to: 1, duration: 3.hours

  # At most one pass per hub and per half day: an address Nominatim does not
  # know is not asked again at every visit of the screen.
  THROTTLE = 12.hours

  def self.catch_up(hub)
    return unless hub.training_locations.to_place.exists?
    return unless Rails.cache.write("venue_geocode/#{hub.id}", true, unless_exist: true, expires_in: THROTTLE)

    perform_later(hub.id)
  end

  def perform(hub_id, location_id = nil, pause: CityGeocoder.pause)
    scope = TrainingLocation.where(hub_id: hub_id).to_place
    scope = scope.where(id: location_id) if location_id
    scope.find_each do |venue|
      point = TrainingLocation.locate(venue.address, pause: pause)
      # Only if nobody placed it, or changed the address, in the meantime.
      if point
        TrainingLocation.where(id: venue.id, address: venue.address, latitude: nil)
                        .update_all(latitude: point.first, longitude: point.last, updated_at: Time.current)
      end
      sleep pause if pause.positive?
    end
  end
end
