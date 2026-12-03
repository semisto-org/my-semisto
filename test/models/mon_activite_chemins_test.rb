require "test_helper"

# `MonActivite::Chemins` porte les chemins de la frise v1 hors d'une vue. Les
# lignes de Campfire et de Ping passent par `dom_id` : sans
# `ActionView::RecordIdentifier`, la requête tombait en 500.
class MonActiviteCheminsTest < ActiveSupport::TestCase
  test "dom_id est disponible, comme dans une vue" do
    chemins = MonActivite::Chemins.new
    projet = Project.new(id: 42)
    assert_equal "project_42", chemins.dom_id(projet)
    assert_equal "ligne_project_42", chemins.dom_id(projet, :ligne)
  end
end
