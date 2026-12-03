require "application_system_test_case"

# #783 — le chemin RÉEL de la gouvernance : depuis l'Adminland, on clique la
# carte « Projets », on lit qui a accès à quoi, et on ouvre un projet d'un clic.
class AdminlandProjectsTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    # Le hub COURANT par défaut : la session du navigateur n'a pas de porte de
    # bascule à visiter en GET.
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @ouvert = Project.create!(hub: @hub, name: "Aaa Verger commun", kind: "circle",
                              access: "all_access", creator: @admin)
    @ferme = Project.create!(hub: @hub, name: "Bbb Dossier sensible", kind: "circle",
                             access: "invite_only", creator: @admin)
    [ @ouvert, @ferme ].each { |p| p.project_memberships.create!(user: @admin) }
    sign_in_as @admin
  end

  test "de l'Adminland à la page Projets, puis au projet lui-même" do
    # v2 (C6, partie B) : la carte du tableau de bord mène à l'écran React ; la
    # page v1 reste en place et s'ouvre à son adresse.
    visit hub_settings_root_path
    assert_selector "[data-testid=hub-settings-projects-link][href='/app/hub/reglages/projets']"
    visit hub_settings_projects_path

    assert_selector "[data-testid=adminland-projects]"
    assert_selector "[data-testid=adminland-project-row]", minimum: 2
    # Les deux modes d'accès sont lisibles côte à côte, ce que l'accueil ne dit pas.
    assert_text I18n.t("ui.adminland_projets_acces_ouvert")
    assert_text I18n.t("ui.adminland_projets_acces_invitation")
    assert_selector "[data-testid=adminland-project-member]", text: @admin.display_name
    screenshot_fullpage("783-adminland-projects")

    click_on "Aaa Verger commun"
    assert_current_path project_path(@ouvert)
  end

  test "archiver un projet depuis la liste le fait descendre dans « Archivés »" do
    visit hub_settings_projects_path
    assert_selector "[data-testid=adminland-section-ouverts]", text: "Aaa Verger commun"
    within("[data-testid=adminland-project-row][data-project-id='#{@ferme.id}']") do
      accept_confirm { find("[data-testid=adminland-project-archive] button").click }
    end
    assert_selector "[data-testid=adminland-section-archives] [data-testid=adminland-archived-project-row]",
                    text: "Bbb Dossier sensible"
    assert_equal "archived", @ferme.reload.status
    screenshot_fullpage("adminland-projects-sections")
  end

  test "le tableau de bord de l'Adminland porte la carte" do
    visit hub_settings_root_path
    assert_selector "[data-testid=hub-settings-projects-link]", text: I18n.t("ui.adminland_projets_titre")
    screenshot_fullpage("783-adminland-dashboard")
  end
end
