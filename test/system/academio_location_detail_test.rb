require "application_system_test_case"

# Phase 6b (parité Academy, inc. 7) — fiche enrichie d'un lieu de formation. Capture.
class AcademioLocationDetailTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @hub.training_types.create!(name: "Stage d'initiation")
    @hub.training_types.create!(name: "Cycle long")
    @location = @hub.training_locations.create!(name: "Ferme des 4 Sources", location_type: "ferme",
      address: "Rue des Sources, Yvoir", capacity: 25, country: "Belgique", has_accommodation: true,
      latitude: 50.328, longitude: 4.883, website_url: "https://4sources.be",
      description: "Ferme pédagogique de 15 ha avec gîtes.", photo_gallery: %w[https://x/1.jpg])
  end

  test "the location detail form renders the enriched fields" do
    sign_in_as @user
    visit edit_academio_location_path(@location)
    assert_selector "[data-testid=location-form]"
    assert_field "training_location[capacity]", with: "25"
    assert_selector "[data-testid=loc-accommodation]"
    assert_selector "[data-testid=loc-compatible-types-field]"
    screenshot_responsive("academio-location-detail")
  end
end
