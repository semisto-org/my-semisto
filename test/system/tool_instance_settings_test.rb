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

  # Attend qu'un bloc renvoie une valeur truthy (le PATCH de l'écran React a abouti en base).
  def wait_until(timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    loop do
      result = yield
      return result if result
      return nil if Time.now > deadline
      sleep 0.1
    end
  end

  test "éditer un lien externe depuis les réglages du projet : titre, adresse et description" do
    visit "/app/projects/#{@project.id}/settings"
    click_link "Réglages de Drive"

    assert_selector "h1", text: "Réglages de l'outil", wait: ATTENTE_SERVEUR
    fill_in "Nom", with: "Drive Semisto"
    fill_in "Description", with: "Les devis 2026."
    screenshot_fullpage("808-reglages-de-l-outil")
    click_button "Enregistrer"

    assert wait_until(timeout: ATTENTE_SERVEUR) { @lien.reload.name == "Drive Semisto" }, "le nom est enregistré"
    assert_equal "Les devis 2026.", @lien.description

    visit project_path(@project, ancienne: 1)
    assert_selector "a[data-testid=project-tab-#{@lien.id}][title='Les devis 2026.']", text: "Drive Semisto"
  end

  test "renommer un outil métier depuis les réglages du projet, et voir l'onglet suivre" do
    tableau = @project.install_tool!(kind: "message_board", creator: @user)

    visit "/app/projects/#{@project.id}/settings/tools/#{tableau.id}"
    assert_selector "h1", text: "Réglages de l'outil", wait: ATTENTE_SERVEUR
    fill_in "Nom", with: "Les annonces du verger"
    click_button "Enregistrer"

    assert wait_until(timeout: ATTENTE_SERVEUR) { tableau.reload.name == "Les annonces du verger" }, "le nom est enregistré"
    visit project_path(@project, ancienne: 1)
    assert_selector "a[data-testid=project-tab-#{tableau.id}]", text: "Les annonces du verger"
  end
end
