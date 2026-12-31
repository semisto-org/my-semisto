require "application_system_test_case"

# #814 — le ··· du projet au navigateur : « Copier le lien » et « Quitter ce
# projet », avec sa confirmation. Source de la capture jointe à la PR.
class ProjectMenuLeaveTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @other_one = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    sign_in_as @user
  end

  test "le ··· du projet porte « Copier le lien » et « Quitter ce projet »" do
    visit project_path(@project, ancienne: 1)
    js_click "[data-testid=project-settings-menu] summary, [data-testid=project-settings-menu] button"

    assert_selector "[data-testid=project-copy-link]"
    assert_selector "[data-testid=project-leave]"
    # Capture SANS redimensionnement : `screenshot_fullpage` change la taille de
    # la fenêtre deux fois, et le panneau ouvert n'y survit pas dans un état où
    # le `turbo_confirm` se déclenche encore. Un menu déroulant se photographie
    # de toute façon à la taille où on l'utilise.
    FileUtils.mkdir_p(Rails.root.join("tmp", "screenshots"))
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "814-menu-du-projet-desktop.png").to_s)

    accept_confirm { find("[data-testid=project-leave]").click }

  # `assert_selector "h1"` ne prouvait RIEN : un `<h1>` existe sur presque
  # toutes les pages, y compris celle qu'on vient de quitter. L'attente passait
  # instantanément et le `reload` lisait la base avant que le départ ait
  # atterri (relevé au banc du 2026-08-27 — la même famille que #955/#956 :
  # l'oracle était déjà vrai avant l'action).
  #
  # On attend donc le FAIT lui-même. La page d'arrivée, elle, n'est pas le
  # sujet : quitter un projet peut mener à la grille ou ailleurs selon le
  # contexte, et l'asserter reviendrait à figer une redirection.
  wait_for_database!("le départ du projet n'a pas atterri") do
    !@project.reload.members.include?(@user)
  end
  assert_not_includes @project.members, @user
    assert_includes @project.members, @other_one
  end
end
