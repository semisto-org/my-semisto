require "test_helper"

# Phase 6b (parité Academy, inc. 7) — fiche enrichie d'un lieu de formation :
# capacité, hébergement, géoloc, type, types compatibles, galerie, site.
class AcademioLocationsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @type = @hub.training_types.create!(name: "Stage")
    @location = @hub.training_locations.create!(name: "Ferme des 4 Sources")
  end

  test "enregistre l'enrichissement (capacité, hébergement, géoloc, types compatibles, galerie)" do
    patch academio_location_path(@location), params: { training_location: {
      name: "Ferme des 4 Sources", location_type: "ferme", capacity: 25, country: "Belgique",
      has_accommodation: "1", latitude: "50.328", longitude: "4.883", website_url: "https://4sources.be",
      compatible_training_type_ids: [ @type.id ], photo_gallery: "https://x/1.jpg\nhttps://x/2.jpg"
    } }
    assert_response :redirect

    @location.reload
    assert_equal 25, @location.capacity
    assert @location.has_accommodation
    assert @location.coordinates?
    assert_equal [ @type.id ], @location.compatible_training_type_ids
    assert_equal [ @type ], @location.compatible_training_types.to_a
    assert_equal [ "https://x/1.jpg", "https://x/2.jpg" ], @location.photo_gallery
  end

  test "capacité négative refusée" do
    patch academio_location_path(@location), params: { training_location: { name: "Ferme des 4 Sources", capacity: -5 } }
    assert_response :redirect
    assert_nil @location.reload.capacity
  end

  test "isolation hub : fiche d'un lieu d'un autre hub → 404" do
    other = hubs(:catalunya).training_locations.create!(name: "Ailleurs")
    get edit_academio_location_path(other)
    assert_response :not_found
  end
end
