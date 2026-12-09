require "test_helper"

# 2026-10-28 (Michael) — la barre d'Academy : Activités (l'accueil), Tâches, Annuaire,
# Idées, Reporting, Documents, Réglages. Plus d'« Aujourd'hui » ni de « Saison ».
class AcademioNavOrderTest < ActionDispatch::IntegrationTest
  setup do
    user = users(:one)
    hub = hubs(:wallonie)
    sign_in_as user
    post switch_hub_path(hub)
    InterfaceGrant.create!(user: user, interface: "academio", hub: hub)
  end

  test "les onglets de la lentille, dans l'ordre" do
    get academio_activities_path
    labels = css_select("[data-testid^=academio-tab-]").map { |a| a.text.squish }
    assert_equal [ "Activités", "Tâches", "Annuaire", "Idées", "Reporting", "Documents", "Réglages" ], labels
  end

  test "l'accueil de la lentille est Activités ; la Saison n'existe plus" do
    get academio_root_path
    assert_redirected_to academio_activities_path
    get "/academio/planning"
    assert_redirected_to academio_activities_path
  end

  test "chaque onglet à plusieurs pages les montre en onglets secondaires" do
    {
      academio_activities_path => [ "Activités", "Types d'activité", "Experience" ],
      academio_participants_path => [ "Participant·es", "Formateur·rices", "Lieux", "Réseau Academy" ],
      academio_finances_path => [ "Finances", "Remplissage" ],
      academio_locations_path => [ "Lieux", "Codes promo", "Bons-cadeaux" ]
    }.each do |path, attendu|
      get path
      assert_equal attendu, css_select("[data-testid^=academio-subtab-]").map { |a| a.text.squish }, path
      assert_select "[data-testid^=academio-subtab-][aria-current=page]", 1
    end
    get academio_ideas_path
    assert_select "[data-testid=academio-subtabs]", 0
  end
end
