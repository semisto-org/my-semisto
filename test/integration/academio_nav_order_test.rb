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

  test "l'accueil de la lentille est Activités ; la Saison n'existe plus" do
    get academio_root_path
    assert_redirected_to "/app/academy"
    get "/academio/planning"
    assert_redirected_to academio_activities_path
  end
end
