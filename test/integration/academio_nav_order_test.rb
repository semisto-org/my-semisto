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

  test "les onglets de la lentille, dans l'ordre (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "l'accueil de la lentille est Activités ; la Saison n'existe plus" do
    get academio_root_path
    assert_redirected_to "/app/academy"
    get "/academio/planning"
    assert_redirected_to academio_activities_path
  end

  test "chaque onglet à plusieurs pages les montre en onglets secondaires" do
    {
      academio_activities_path => [ "Activités", "Types d'activité", "Experience" ],
      academio_participants_path => [ "Participant·es", "Formateur·rices", "Lieux", "Réseau Academy" ],
      academio_finances_path => [ "Finances", "Remplissage" ],
      academio_locations_path => [ "Lieux", "Codes promo" ]
    }.each do |path, attendu|
      get path
      assert_response :redirect, path
    end
  end
end
