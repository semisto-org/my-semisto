require "application_system_test_case"

# « Ajouter un outil » (spec Michael 2026-07-07, déplacé dans « Réglages du
# projet » le 2026-10-28) : le champ URL n'apparaît que pour un lien externe,
# et l'outil ajouté devient le dernier onglet du projet. Les onglets se
# réordonnent dans les mêmes réglages.
class ProjectToolModalTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle outils", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", creator: @user)
    @todos = @project.install_tool!(kind: "todoset", creator: @user)
  end

  test "l'URL n'apparaît que pour un lien externe, et l'outil devient un onglet" do
    sign_in_as @user
    visit edit_project_path(@project, ancienne: 1)

    within "[data-testid=add-tool-form]" do
      assert_no_selector "[data-tool-form-target=urlRow] input", visible: :visible
      select "Lien externe", from: "Outil"
      assert_selector "[data-tool-form-target=urlRow] input", visible: :visible

      fill_in "Nom (optionnel)", with: "Loomio"
      fill_in "URL (lien externe)", with: "https://loomio.org"
      click_button I18n.t("ui.reglages_ajouter_bouton")
    end
    # Ajouter l'outil renvoie aux réglages du projet, que l'app redirige vers l'écran React :
    # on le constate, puis on relit les onglets sur la page v1 (`?ancienne=1`).
    assert_current_path %r{\A/app/projects/#{@project.id}/settings}, wait: ATTENTE_SERVEUR
    visit edit_project_path(@project, ancienne: 1)
    assert_selector "[data-testid=project-tabs-settings] input[value=Loomio]"

    visit project_path(@project, ancienne: 1)
    assert_selector "[data-testid=project-tabs] a", text: "Loomio"
  end

  test "les flèches réordonnent les onglets, « Enregistrer » pose l'ordre" do
    sign_in_as @user
    visit edit_project_path(@project, ancienne: 1)

    find("[data-testid=tab-up-#{@todos.id}]").click
    click_button I18n.t("ui.enregistrer")

    # L'enregistrement revient au projet, dont l'accueil est l'écran React : on le constate, puis
    # on relit l'ordre des onglets sur la page v1 (`?ancienne=1`).
    assert_current_path %r{\A/app/projects/#{@project.id}\z}, wait: ATTENTE_SERVEUR
    visit project_path(@project, ancienne: 1)
    assert_selector "[data-testid=project-tabs] a[data-testid=project-tab-activity][aria-current=page]"
    onglets = all("[data-testid=project-tabs] a").map { |a| a["data-testid"] }
    assert_equal [ "project-tab-activity", "project-tab-#{@todos.id}", "project-tab-#{@board.id}" ], onglets
  end
end
