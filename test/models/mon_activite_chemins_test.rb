require "test_helper"

# `MonActivite::Chemins` porte les chemins de la frise v1 hors d'une vue. Les
# lignes de Campfire et de Ping passent par `dom_id` : sans
# `ActionView::RecordIdentifier`, la requête tombait en 500.
class MonActiviteCheminsTest < ActiveSupport::TestCase
  test "dom_id est disponible, comme dans une vue" do
    paths = MonActivite::Chemins.new
    project = Project.new(id: 42)
    assert_equal "project_42", paths.dom_id(project)
    assert_equal "ligne_project_42", paths.dom_id(project, :ligne)
  end
end
