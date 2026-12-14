require "application_system_test_case"

# #825 — l'écran de réglages d'une INSTANCE d'outil, vu au navigateur : la
# section n'apparaît que pour les types qui déclarent des réglages, et décocher
# une case coupe réellement le réglage (le champ caché porte le « décoché »).
class ToolPerInstanceSettingsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Le hub COURANT par défaut (le premier de ses adhésions) : la session du
    # navigateur n'a pas de porte de bascule à visiter en GET.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger de Purnode", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @calendrier = @project.install_tool!(kind: "schedule", name: "Agenda des visites", creator: @user)
    sign_in_as @user
  end

  test "la section des réglages s'affiche et la case se décoche pour de bon" do
    visit edit_project_tool_path(@project, @calendrier, ancienne: 1)
    assert_selector "[data-testid='tool-settings-fieldset']"
    assert_selector "[data-testid='tool-setting-show-dated-todos']"
    screenshot_fullpage("825-reglages-instance")

    # Décocher, enregistrer : le réglage tient en base.
    js_click "[data-testid='tool-setting-show-dated-todos']"
    js_submit "[data-testid='tool-settings-submit']"
    assert_no_selector "[data-testid='tool-settings-form']" # a quitté l'écran

    assert_not @calendrier.reload.show_dated_todos?
  end
end
