require "test_helper"

# 1159 (Home screen) — favoris de projets : épingle perso réutilisant
# ProjectMembership.starred, section « Favoris » en tête du Home.
class ProjectFavoritesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one) # admin wallonie
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "star bascule le favori et épingle le projet dans Favoris sur le Home" do
    membership = @project.project_memberships.find_by!(user: @user)
    assert_not membership.starred?

    patch star_project_path(@project)
    assert_redirected_to root_path
    assert membership.reload.starred?, "le favori doit être activé"

    get root_path(ancienne: 1)
    assert_response :success
    assert_match "Favoris", response.body
    assert_match "Verger conservatoire", response.body

    # second appel = retrait des favoris
    patch star_project_path(@project)
    assert_not membership.reload.starred?, "le favori doit être désactivé"
  end

  test "épingler un projet all_access sans adhésion préalable en crée une" do
    other = Project.create!(hub: @hub, name: "Pépinière école", kind: "circle",
                            creator: users(:two), access: "all_access")
    assert_nil other.project_memberships.find_by(user: @user)

    assert_difference -> { ProjectMembership.count }, 1 do
      patch star_project_path(other)
    end
    assert other.project_memberships.find_by!(user: @user).starred?
  end

  test "un membre ne peut pas épingler un projet invite_only qu'il ne voit pas" do
    hidden = Project.create!(hub: @hub, name: "Secret", kind: "circle",
                             creator: @user, access: "invite_only")

    sign_in_as users(:two) # membre simple, non admin, non membre du projet
    post switch_hub_path(@hub)

    assert_no_difference -> { ProjectMembership.count } do
      patch star_project_path(hidden)
    end
    assert_response :not_found
  end
end
