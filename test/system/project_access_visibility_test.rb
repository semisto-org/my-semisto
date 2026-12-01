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

  test "le header dit le mode, et la phrase de « Qui participe » le bascule" do
    visit project_path(@project)
    assert_selector "[data-testid=pt-project-access][data-state=invite_only]", text: "Sur invitation"
    screenshot_fullpage("744-header-sur-invitation")

    # Le libellé du header MÈNE à la phrase — c'est tout son intérêt.
    js_click "[data-testid=pt-project-access]"
    assert_current_path project_people_path(@project)
    assert_selector "[data-testid=access-sentence]", text: /Ce projet est sur invitation/
    screenshot_fullpage("744-phrase-sur-invitation")

    # La bascule, en lien dans la phrase. Le PATCH redirige vers la page du
    # projet : on attend CE signal d'écran avant de lire la base — sinon on lit
    # avant que la requête soit arrivée.
    js_click "[data-testid=toggle-access]"
    assert_selector "[data-testid=pt-project-access][data-state=all_access]", text: "Tout le hub"
    assert_equal "all_access", @project.reload.access

    visit project_people_path(@project)
    assert_selector "[data-testid=access-sentence]", text: /Ce projet est accessible à tout le hub/
    screenshot_fullpage("744-phrase-tout-le-hub")

    # Retour, dans l'autre sens.
    visit project_people_path(@project)
    js_click "[data-testid=toggle-access]"
    assert_selector "[data-testid=pt-project-access][data-state=invite_only]", text: "Sur invitation"
    assert_equal "invite_only", @project.reload.access
  end

  test "un écran d'OUTIL porte le même libellé, dans son fil" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    visit todoset_path(todoset)
    # Le badge suit les miettes mais vit DEHORS du <nav> : un fil d'Ariane est la
    # liste des ancêtres, et le mode d'accès n'en est pas un
    # (`chat_visual_parity_test` compte là-dessus).
    assert_selector "[data-testid=perma-toolbar] [data-testid=pt-project-access]", text: "Sur invitation"
    assert_no_selector "[data-testid=perma-crumbs] [data-testid=pt-project-access]"
  end
end
