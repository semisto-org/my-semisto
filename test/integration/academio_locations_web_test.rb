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

  # Passe UX/CDO 2026-07-14 — la confirmation de suppression d'un objet RÉFÉRENTIEL annonce
  # son COÛT, pas une question vide (« es-tu sûr ? », à quoi personne ne répond non). Un lieu
  # n'a pas de corbeille pour le rattraper : la modale tient lieu du filet qui lui manque, et
  # le décompte des activités rattachées ne peut venir que du serveur.
  test "la confirmation de suppression d'un lieu annonce le nombre d'activités rattachées" do
    2.times do |i|
      Project.create!(hub: @hub, name: "Formation #{i}", kind: "academy",
                      training_location: @location, creator: @user)
    end

    get edit_academio_location_path(@location)
    assert_response :success
    assert_select "[data-testid=confirm-delete-dialog]"
    assert_select "[data-testid=confirm-delete-impact]",
                  text: I18n.t("academio.locations.confirm_impact", count: 2)
  end

  test "sans activité rattachée, la confirmation le dit — pas de faux décompte" do
    get edit_academio_location_path(@location)
    assert_response :success
    assert_select "[data-testid=confirm-delete-impact]",
                  text: I18n.t("academio.locations.confirm_impact", count: 0)
  end

  test "la liste donne accès à la fiche complète du lieu" do
    get academio_locations_path
    assert_response :success
    assert_select "[data-testid=location-edit-full][href=?]", edit_academio_location_path(@location)
    assert_select "[data-testid=location-summary]"
  end

  test "la fiche enrichie rend tous les champs" do
    get edit_academio_location_path(@location)
    assert_response :success
    assert_select "[data-testid=location-form]"
    %w[loc-capacity loc-accommodation loc-compatible-types-field loc-gallery].each do |tid|
      assert_select "[data-testid=#{tid}]", 1
    end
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
