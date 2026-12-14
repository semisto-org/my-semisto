require "application_system_test_case"

# #744 — le geste RÉEL : basculer le mode d'accès dans les deux sens depuis la
# phrase de « Qui participe », et voir le libellé court du header suivre.
class ProjectAccessVisibilityTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle",
                               creator: @user, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  test "le header dit le mode et mène à « Personnes »" do
    visit project_path(@project, ancienne: 1)
    assert_selector "[data-testid=pt-project-access][data-state=invite_only]", text: "Sur invitation"
    screenshot_fullpage("744-header-sur-invitation")

    # La bascule vit maintenant sur l'écran React « Personnes » (vitest et
    # api_my_project_people_test) ; ici on épingle le libellé du header.
    assert_selector "[data-testid=pt-project-people][href='#{project_people_path(@project)}']"
  end

  test "un écran d'OUTIL porte le même libellé, dans son fil" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    visit todoset_path(todoset, ancienne: 1)
    # Le badge suit les miettes mais vit DEHORS du <nav> : un fil d'Ariane est la
    # liste des ancêtres, et le mode d'accès n'en est pas un
    # (`chat_visual_parity_test` compte là-dessus).
    assert_selector "[data-testid=perma-toolbar] [data-testid=pt-project-access]", text: "Sur invitation"
    assert_no_selector "[data-testid=perma-crumbs] [data-testid=pt-project-access]"
  end
end
