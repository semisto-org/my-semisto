require "test_helper"

# #893 — le marqueur de démonstration, côté ÉCRAN.
#
# Le marqueur en base suffit aux requêtes ; il ne suffit pas à un humain. Un
# projet fictif qui ressemble en tout point à un projet réel est un piège pour le
# premier membre qui tombe dessus après la présentation. Ces cas fixent l'autre
# moitié du critère : « identifiable sans ambiguïté ».
class DemoBadgeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "admin" }
    sign_in_as @user
    post switch_hub_path(@hub)

    @demo = @hub.projects.create!(name: "DÉMO — Cursus", kind: "academy", creator: @user,
                                  demo: true, access: "all_access")
    @genuine = @hub.projects.create!(name: "Cursus 2026-2027", kind: "academy", creator: @user,
                                  access: "all_access")
  end

  test "la page d'un projet de démonstration porte le badge, celle d'un projet réel non" do
    get project_path(@demo, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=demo-badge]", 1, "le projet de démonstration ne s'annonce pas"

    get project_path(@genuine, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=demo-badge]", 0, "un projet RÉEL est marqué comme démonstration"
  end

  test "la carte du tableau de bord porte le badge, une seule fois, sur le bon projet" do
    get projects_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=project-card-#{@demo.id}] [data-testid=demo-badge]", 1
    assert_select "[data-testid=project-card-#{@genuine.id}] [data-testid=demo-badge]", 0
  end

  # Le filet contre l'oubli le plus probable : quelqu'un retire le badge de la
  # carte « pour alléger ». Le libellé doit rester lisible sans le survol.
  test "le badge dit DÉMO en toutes lettres, pas seulement en infobulle" do
    get project_path(@demo, ancienne: 1)
    assert_select "[data-testid=demo-badge]", text: /Démo/i
  end
end
