require "application_system_test_case"

# 1176 §6.2 — le geste complet, VU au navigateur : ouvrir le ··· du projet,
# atteindre « Nom et description », changer le nom, et le retrouver en titre.
# L'intégration couvre le contrat et l'accès ; ici on vérifie que le chemin
# existe pour un doigt et pas seulement pour une requête.
class ProjectRenameTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Le hub actif est celui que l'application choisirait elle-même — première
    # adhésion (`Tenancy#current_membership`). Le supposer, c'est créer le projet
    # dans un hub où la session n'ira jamais, et lire un 404 comme un bug d'écran.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  test "renommer un projet depuis son menu ···, et le voir en titre" do
    visit project_path(@project, ancienne: 1)
    assert_selector "h1", text: "Abbaye de Leffe"

    js_click "[data-testid=project-settings-menu] summary, [data-testid=project-settings-menu] button"
    js_click "[data-testid=project-rename]"

    # Le lien mène aux réglages, que l'app redirige vers l'écran React : on le constate, puis on
    # ouvre le formulaire v1 (`?ancienne=1`) pour le geste de renommage.
    assert_current_path %r{\A/app/projects/#{@project.id}/settings}, wait: ATTENTE_SERVEUR
    visit edit_project_path(@project, ancienne: 1)
    assert_selector "[data-testid=project-rename-form]"
    screenshot_responsive("projet-nom-et-description")
    js_fill "project_name", "Abbaye de Maredsous"
    js_submit "[data-testid=project-rename-submit]"

    # Le projet renommé s'ouvre sur son accueil React ; le titre se relit sur la page v1.
    assert_current_path %r{\A/app/projects/#{@project.id}\z}, wait: ATTENTE_SERVEUR
    assert_equal "Abbaye de Maredsous", @project.reload.name
    visit project_path(@project, ancienne: 1)
    assert_selector "h1", text: "Abbaye de Maredsous"
    screenshot_responsive("projet-renomme")
  end

  # Un nom vide ne doit pas laisser l'utilisateur devant un écran muet : le
  # refus de validation revient en alerte, et l'ancien nom tient.
  test "un nom vide est refusé et le dit" do
    visit edit_project_path(@project, ancienne: 1)
    js_fill "project_name", ""
    js_submit "[data-testid=project-rename-submit]"

    assert_text I18n.t("flash.projects.update_failed", errors: "").split("%").first.strip, wait: ATTENTE_SERVEUR
    assert_equal "Abbaye de Leffe", @project.reload.name
  end
end
