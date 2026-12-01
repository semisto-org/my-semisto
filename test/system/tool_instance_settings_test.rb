require "application_system_test_case"

# #808 — les gestes sur une instance d'outil, VUS au navigateur : atteindre les
# réglages depuis « Réglages du projet » (2026-10-28), renommer, et voir
# l'onglet suivre.
class ToolInstanceSettingsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    @lien = @project.install_tool!(kind: "external_link", name: "Drive",
                                   url: "https://exemple.test/devis", creator: @user)
    sign_in_as @user
  end

  test "éditer un lien externe depuis les réglages du projet : titre, adresse et description" do
    visit edit_project_path(@project)
    js_click "[data-testid=tool-settings-#{@lien.id}]"

    assert_selector "[data-testid=tool-settings-form]"
    js_fill "tool_name", "Drive Semisto"
    js_fill "tool_description", "Les devis 2026."
    screenshot_fullpage("808-reglages-de-l-outil")
    js_submit "[data-testid=tool-settings-submit]"

    assert_selector "[data-testid=project-tabs-settings]"
    @lien.reload
    assert_equal "Drive Semisto", @lien.name
    assert_equal "Les devis 2026.", @lien.description

    visit project_path(@project)
    assert_selector "a[data-testid=project-tab-#{@lien.id}][title='Les devis 2026.']", text: "Drive Semisto"
  end

  test "renommer un outil métier depuis les réglages du projet, et voir l'onglet suivre" do
    tableau = @project.install_tool!(kind: "message_board", creator: @user)

    visit edit_project_path(@project)
    js_click "[data-testid=tool-settings-#{tableau.id}]"

    assert_selector "[data-testid=tool-settings-form]"
    js_fill "tool_name", "Les annonces du verger"
    js_submit "[data-testid=tool-settings-submit]"

    assert_selector "[data-testid=project-tabs-settings]"
    assert_equal "Les annonces du verger", tableau.reload.name
    visit project_path(@project)
    assert_selector "a[data-testid=project-tab-#{tableau.id}]", text: "Les annonces du verger"
  end
end
