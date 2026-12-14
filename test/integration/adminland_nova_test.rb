require "test_helper"

class AdminlandNovaTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)   # admin of wallonie (fixtures)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # ISC-34 — configure Nova skill repos in Adminland.
  test "admin adds and removes a Nova skill repo" do
    assert_difference -> { @hub.nova_skill_repos.count }, 1 do
      post hub_settings_nova_skill_repos_path, params: { nova_skill_repo: { repo_url: "https://github.com/semisto/nova-skills" } }
    end
    repo = @hub.nova_skill_repos.order(:created_at).last
    # La liste des dépôts est dans l'écran Nova en React : la page v1 y redirige.
    get hub_settings_nova_skill_repos_path
    assert_redirected_to "/app/hub/settings/nova"
    get "/api/v1/my/hub/settings/nova"
    assert_equal [ "https://github.com/semisto/nova-skills" ], JSON.parse(response.body)["hub_nova_settings"]["repos"].map { |r| r["url"] }

    assert_difference -> { @hub.nova_skill_repos.count }, -1 do
      delete hub_settings_nova_skill_repo_path(repo)
    end
  end

  # ISC-33 — admin opts a project in/out of the cross-hub Nova network.
  test "admin toggles a project's Nova network sharing" do
    project = Project.create!(hub: @hub, name: "École démo", kind: "academy", creator: @admin)
    assert_difference -> { NovaSharingRule.count }, 1 do
      post project_nova_sharing_path(project)
    end
    assert project.reload.shared_to_nova_network?

    assert_difference -> { NovaSharingRule.count }, -1 do
      delete project_nova_sharing_path(project)
    end
    refute project.reload.shared_to_nova_network?
  end
end
