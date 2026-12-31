require "test_helper"

# Phase 6b.2a — TrainingLocation : référentiel hub-scopé (ISC-204), patron Tag/Pole.
class TrainingLocationTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "hub-scopé : refuse la création sans hub" do
    assert_predicate TrainingLocation, :hub_scoped?
    location = TrainingLocation.new(name: "Grange")
    assert_not location.valid?
    assert_includes location.errors.attribute_names, :hub
  end

  test "le site web : http(s) seulement, https:// ajouté à une saisie sans schéma" do
    venue = @hub.training_locations.create!(name: "Grange", website_url: "  exemple.org/grange ")
    assert_equal "https://exemple.org/grange", venue.website_url
    assert_not venue.update(website_url: "javascript:alert(1)")
    assert venue.update(website_url: "")
  end

  test "une adresse ancienne hors http(s) ne bloque pas l'enregistrement du reste" do
    venue = @hub.training_locations.create!(name: "Grange")
    TrainingLocation.where(id: venue.id).update_all([ "website_url = ?", "ferme des 4 sources" ])
    venue.reload
    assert venue.update(name: "Grange du bas", website_url: venue.website_url)
  end

  test "exige un nom" do
    assert_not @hub.training_locations.new(name: "").valid?
  end

  test "nom unique par hub (insensible à la casse)" do
    @hub.training_locations.create!(name: "Ferme des 4 Sources")
    dup = @hub.training_locations.new(name: "ferme des 4 sources")
    assert_not dup.valid?
    assert_includes dup.errors.attribute_names, :name
  end

  test "isolation : le même nom est libre dans un autre hub" do
    @hub.training_locations.create!(name: "Grange")
    assert hubs(:catalunya).training_locations.new(name: "Grange").valid?
  end
end
