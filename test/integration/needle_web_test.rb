require "test_helper"

class NeedleWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # MASQUAGE du 2026-08-03 (décision Michael : « masque cette feature pour le
  # moment »). Le chemin de données reste entier — c'est ce qui distingue masquer
  # de supprimer, et ce que ce test épingle : la donnée se pose toujours, elle ne
  # s'affiche plus nulle part. Le jour où la jauge revient, c'est ce test qui
  # rougit le premier et dit où la rebrancher.
  test "l'aiguille se pose toujours en base, et ne s'affiche plus nulle part" do
    assert_difference -> { NeedleUpdate.count }, 1 do
      post project_needle_updates_path(@project), params: { needle_update: { status: "some_risk", note: "Attente client" } }
    end
    assert_equal "some_risk", @project.reload.current_needle.status

    follow_redirect!
    assert_no_match(/Risque modéré/, response.body,
      "la santé du projet est masquée : son libellé ne doit plus paraître sur la page projet")

    get reports_path(ancienne: 1)
    assert_no_match(/Risque modéré/, response.body,
      "Mission Control est masqué avec la jauge qui l'alimente")
    assert_select "[data-testid=mission-control]", 0
  end

  test "la page projet n'offre plus de poser la santé, ni à un membre ni à un visiteur" do
    @project.needle_updates.create!(person: @user, status: "concerned", note: "Sols pauvres")

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=needle-trigger]", 0
    NeedleUpdate::STATUSES.each do |status|
      assert_select "[data-testid=needle-option-#{status}]", 0
    end
    assert_select "[data-testid=needle-note]", 0
    assert_no_match(/Inquiétant/, response.body,
      "l'état déjà saisi reste en base mais ne se lit plus à l'écran")
  end

  test "creating a needle update via the dropdown turbo-replaces the pill in place" do
    assert_difference -> { NeedleUpdate.count }, 1 do
      post project_needle_updates_path(@project),
           params: { needle_update: { status: "some_risk", note: "Attente client" } },
           as: :turbo_stream
    end
    assert_response :success
    assert_match "turbo-stream", response.body
    assert_match "project_needle", response.body
    assert_match "Risque modéré", response.body
    assert_equal "some_risk", @project.reload.current_needle.status
  end

  test "a hub member who is not a project member cannot change the health" do
    sign_in_as users(:two) # member of Wallonie, but not of @project
    post switch_hub_path(@hub)

    assert_no_difference -> { NeedleUpdate.count } do
      post project_needle_updates_path(@project), params: { needle_update: { status: "concerned" } }
    end
    assert_response :forbidden
  end

  test "hub isolation: a project in another hub is not reachable from the active hub" do
    catalunya = hubs(:catalunya)
    other = Project.create!(hub: catalunya, name: "Hort Català", kind: "design", creator: @user)
    other.project_memberships.create!(user: @user)
    # Active hub is Wallonie; the Catalunya project must not be found here.
    assert_no_difference -> { NeedleUpdate.count } do
      post project_needle_updates_path(other), params: { needle_update: { status: "some_risk" } }
    end
    assert_response :not_found
  end
end
