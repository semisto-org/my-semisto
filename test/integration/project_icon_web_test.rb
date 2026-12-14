require "test_helper"

# ISC-596 — parité Basecamp « Project icons, avatars, and logos ».
#
# Chez eux, chaque projet peut recevoir une image (icône/logo), affichée partout
# où le projet apparaît. Chez nous : pose et retrait depuis « Réglages du
# projet » (le ··· jusqu'au 2026-10-28), affichage via le registre `shared/_project_icon` (carte
# projet, en-tête du projet, menu de saut) — et SANS image, l'affichage d'avant
# reste l'affichage : pastille d'initiale colorée par pôle sur la carte,
# pastille deux-lettres au menu de saut, rien de plus à l'en-tête.
class ProjectIconWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "sans image, la carte et le menu de saut gardent leur pastille, l'en-tête rien" do
    get projects_path(ancienne: 1)
    assert_response :success
    # La carte ET le menu de saut passent par le registre — au moins deux replis,
    # aucune image.
    assert_select "[data-testid=project-icon-fallback]", minimum: 2
    assert_select "[data-testid=project-icon-image]", 0

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-header-icon]", 0
  end

  # 2026-10-28 — l'image quitte le ··· pour « Réglages du projet ».
  test "les réglages du projet offrent l'upload, et le retrait seulement s'il y a une image" do
    get project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-icon-input]", 0

    get edit_project_path(@project, ancienne: 1)
    assert_select "form[enctype='multipart/form-data'] [data-testid=project-icon-input]", 1
    assert_select "[data-testid=project-icon-remove]", 0

    @project.icon.attach(io: file_fixture("avatar.png").open, filename: "logo.png", content_type: "image/png")
    get edit_project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-icon-input]", 1
    assert_select "input[type=checkbox][name='project[remove_icon]'][data-testid=project-icon-remove]", 1
  end

  test "cocher « Retirer l'image » dans les réglages purge l'image" do
    @project.icon.attach(io: file_fixture("avatar.png").open, filename: "logo.png", content_type: "image/png")

    patch project_path(@project), params: { project: { name: "Verger", remove_icon: "1" } }
    assert_redirected_to project_path(@project)
    assert_not @project.reload.icon.attached?, "l'image doit être purgée"
  end

  test "poser une image l'affiche sur la carte, l'en-tête et le menu de saut" do
    patch project_path(@project), params: { project: { icon: fixture_file_upload("avatar.png", "image/png") } }
    assert_redirected_to project_path(@project)
    assert @project.reload.icon.attached?, "l'image doit être attachée au projet"

    get projects_path(ancienne: 1)
    assert_response :success
    # Carte + menu de saut : l'image du registre, avec son repli rendu en dessous
    # (révélé par avatar_controller si le chargement échoue côté client).
    assert_select "[data-testid=project-icon-image]", minimum: 2

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-header-icon]", 1
    assert_select "[data-testid=project-header-icon] img[alt=?]", "Verger"
  end

  test "retirer l'image ramène la pastille d'initiale" do
    @project.icon.attach(io: file_fixture("avatar.png").open, filename: "logo.png", content_type: "image/png")

    delete icon_project_path(@project)
    assert_response :redirect
    assert_not @project.reload.icon.attached?, "l'image doit être purgée"

    get projects_path(ancienne: 1)
    assert_select "[data-testid=project-icon-image]", 0
    assert_select "[data-testid=project-icon-fallback]", minimum: 2
  end

  test "un fichier qui n'est pas une image est refusé avec une erreur lisible" do
    patch project_path(@project), params: { project: { icon: fixture_file_upload("sample.txt", "text/plain") } }
    # `projects#update` redirige toujours (le refus se DIT en alerte — bug Flaya).
    assert_response :redirect
    assert_not @project.reload.icon.attached?, "un non-image ne doit jamais s'attacher"
    # La phrase COMPLÈTE en littéral : full_messages préfixe l'attribut traduit,
    # et une clé manquante ferait fuiter « Icon » (anglais) dans l'alerte.
    assert_includes flash[:alert].to_s, "L'image du projet doit être une image (PNG, JPEG, WebP ou GIF)."
  end

  test "la pastille par pôle reste le DÉFAUT : un projet neuf n'a pas d'image" do
    neuf = Project.create!(hub: @hub, name: "Prairie", kind: "circle", creator: @user)
    assert_not neuf.icon.attached?
  end
end
