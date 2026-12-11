require "test_helper"

class ReportsEverythingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    Recording.compose!(bucket: @project, creator: @user,
                       recordable: Timesheet.new(user: @user, worked_on: Date.current, hours: 3, billable: true), title: "t")
  end

  test "reports show hub-wide hours by project" do
    get reports_path(ancienne: 1)
    assert_response :success
    assert_match "Jardin Dupont", response.body
    assert_match "3", response.body
  end

  # #772 — « La totale » ne liste PLUS les projets : c'est un lanceur à quatre
  # cartes, comme chez eux. Les projets se lisent à l'accueil, qui est fait pour ça.
  #
  # Ce test passait encore après le changement, et c'est ce qui le rendait
  # dangereux : « Jardin Dupont » figure dans le shell (barre, navigation), donc
  # `assert_match` sur le corps entier ne prouvait rien de l'écran. Il dit
  # maintenant ce qui est vrai, et le vérifie DANS le lanceur.
  test "everything est un lanceur, et les projets se lisent à l'accueil" do
    get everything_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=everything-launcher] a", 4
    assert_select "[data-testid=everything-launcher]" do
      assert_select ":match('href', ?)", %r{/projects/}, false, "le lanceur ne liste pas les projets"
    end

    get root_path(ancienne: 1)
    assert_response :success
    assert_match "Jardin Dupont", response.body
  end
end
