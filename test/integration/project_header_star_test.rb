require "test_helper"

# H6 (article 1159) — l'étoile dans l'en-tête du projet. Épingler se décide LÀ
# OÙ L'ON EST : à côté du nom, même donnée (ProjectMembership.starred), même
# verbe (star) que l'étoile de carte de l'accueil. Et revenir là d'où l'on
# vient : étoiler depuis le projet ramène AU projet.
class ProjectHeaderStarTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger étoilable", kind: "circle",
                               access: "all_access", creator: @user)
  end

  test "l'en-tête du projet porte l'étoile" do
    get project_path(@project, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=project-header-star] form[action=?]", star_project_path(@project), 1
  end

  test "étoiler depuis la page projet épingle et ramène au projet" do
    patch star_project_path(@project), headers: { "HTTP_REFERER" => project_path(@project) }

    assert_redirected_to project_path(@project)
    assert ProjectMembership.find_by(user: @user, project: @project).starred,
      "le projet doit être épinglé après le clic"
  end

  # Le bouton de la carte d'accueil vit sans Referer explicite dans les tests —
  # le repli du redirect_back doit rester l'accueil, pas une erreur.
  test "étoiler sans provenance retombe sur l'accueil" do
    patch star_project_path(@project)

    assert_redirected_to root_path
  end
end
