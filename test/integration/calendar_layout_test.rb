require "test_helper"

# Le calendrier prend toute la largeur (demande Michael, 2026-08-04) : l'aside
# de filtrage disparaît, le choix des calendriers à afficher part dans une
# MODALE (dialog natif + contrôleur modal maison), ouverte par un bouton de la
# barre d'outils qui dit combien sont affichés.
class CalendarLayoutTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    2.times do |i|
      p = Project.create!(hub: @hub, name: "Agenda #{i}", kind: "circle",
                          access: "all_access", creator: @user)
      p.install_tool!(kind: "schedule", creator: @user)
    end
  end

  test "plus d'aside : la grille est seule, le filtre vit dans la modale" do
    get calendar_path(ancienne: 1)
    assert_response :success

    assert_select "main aside", 0, "l'aside de filtrage doit avoir disparu"
    assert_select "[data-testid=calendar-projects-trigger]", 1
    assert_select "dialog[data-testid=calendar-projects-modal]", 1
    assert_select "[data-testid=calendar-projects-modal] [data-testid=calendar-project-filter]", 2
  end

  test "le bouton dit combien de calendriers sont affichés" do
    get calendar_path(ancienne: 1)
    assert_select "[data-testid=calendar-projects-trigger]", text: /2/

    single = @hub.projects.find_by!(name: "Agenda 0")
    get calendar_path(project_ids: [ single.id ], ancienne: 1)
    assert_select "[data-testid=calendar-projects-trigger]", text: /1/
  end
end
