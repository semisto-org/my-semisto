require "application_system_test_case"

# #807 — le geste complet au navigateur : jeter un projet depuis son ···, le
# retrouver à l'Adminland, l'en ressortir. L'intégration couvre le contrat et les
# refus ; ici on vérifie que le chemin existe pour un doigt. Source de la capture
# jointe à la PR.
class ProjectTrashTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger expérimental", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  test "jeter un projet, le retrouver à l'Adminland, et l'en ressortir" do
    visit project_path(@project, ancienne: 1)
    js_click "[data-testid=project-settings-menu] summary, [data-testid=project-settings-menu] button"
    assert_selector "[data-testid=project-trash]"

    # La confirmation est un `turbo_confirm` : on l'accepte comme un humain. Vrai
    # clic et non `js_click` ici — un `execute_script` qui ouvre un `confirm`
    # natif ne rend jamais la main au pilote, et le dialogue reste introuvable.
    accept_confirm { find("[data-testid=project-trash]").click }

    # On ATTEND la redirection (et son message) avant de relire la base : sans
    # cette ancre, le `reload` court la requête de vitesse.
    assert_text I18n.t("flash.projects.trashed", name: @project.name)
    assert_equal "trashed", @project.reload.status

    # Sa page n'est plus une porte, même pour l'admin qui vient de le jeter.
    visit project_path(@project, ancienne: 1)
    assert_no_selector "h1", text: "Verger expérimental"

    # La page v1 mène à l'écran React de la corbeille du hub : on y arrive par l'adresse v1, comme un signet.
    visit hub_settings_trash_path
    assert_current_path "/app/hub/reglages/trash", ignore_query: false
    assert_selector "[data-testid=trash-project]", count: 1
    assert_text "Verger expérimental"
    screenshot_fullpage("807-adminland-corbeille")

    click_button "Restaurer le projet Verger expérimental"
    assert_no_selector "[data-testid=trash-project]"
    assert_equal "active", @project.reload.status

    visit project_path(@project, ancienne: 1)
    assert_selector "h1", text: "Verger expérimental"
  end
end
