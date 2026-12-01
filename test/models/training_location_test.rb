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
