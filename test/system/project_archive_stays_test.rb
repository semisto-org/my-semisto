require "application_system_test_case"

# 2026-10-28 (Michael) — archiver un projet laisse sur sa page : le bandeau dit
# « Projet archivé » et offre « Désarchiver ».
class ProjectArchiveStaysTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  test "archiver depuis le ··· reste sur le projet, désarchiver en un clic" do
    visit project_path(@project, ancienne: 1)
    assert_selector "h1", text: "Abbaye de Leffe"

    js_click "[data-testid=project-settings-menu] summary, [data-testid=project-settings-menu] button"
    # La confirmation passe par `window.confirm`, que ce banc headless n'ouvre pas
    # de façon fiable sur un clic scripté : on l'accepte d'avance.
    page.execute_script("window.confirm = () => true")
    js_click "[data-testid=project-archive]"

    assert_selector "[data-testid=project-archived-banner]", text: I18n.t("ui.projet_archive")
    assert_selector "h1", text: "Abbaye de Leffe"
    assert_equal project_path(@project), URI.parse(page.current_url).path
    assert_equal "archived", @project.reload.status
    page.save_screenshot(Rails.root.join("tmp/screenshots/projet-archive-desktop.png").to_s)

    js_click "[data-testid=project-archived-banner-unarchive]"
    assert_no_selector "[data-testid=project-archived-banner]"
    assert_equal "active", @project.reload.status
  end
end
