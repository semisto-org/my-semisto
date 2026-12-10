require "application_system_test_case"

# Docs & Files (#9, art. 1079) — bloc « En publiant, prévenir… » du composer
# document : choisir « des personnes précises » révèle la liste des membres.
class NotifyChooserTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @two = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @two)
    # Le composeur d'un projet ordinaire est celui de l'app React (#294) : le v1 se mesure dans une session Academy.
    session = session_academy!(hub: @hub, user: @user)
    session.project_memberships.create!(user: @two)
    @vault = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "choosing precise people reveals the member picker" do
    sign_in_as @user
    visit new_vault_document_path(@vault)
    assert_selector "[data-testid=notify-chooser]"
    assert_no_selector "[data-testid=notify-picker]:not([hidden])"

    choose I18n.t("ui.notify_selected")
    assert_selector "[data-testid=notify-picker]:not([hidden])", wait: ATTENTE_SERVEUR
    # 2026-10-31 — le choix se fait dans le champ de personnes avec recherche.
    assert_selector "[data-testid=notify-user-field]"
    find("[data-testid=notify-user-input]").fill_in with: "two"
    assert_selector "[data-testid=notify-user-field] [role=option]", minimum: 1, wait: ATTENTE_SERVEUR
    screenshot_responsive("notify-chooser")
  end
end
