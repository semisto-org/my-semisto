require "test_helper"

# ISC-108→115 — Adminland Nova usage view: admin-only, hub-scoped, filterable.
class AdminlandNovaUsageTest < ActionDispatch::IntegrationTest
  setup do
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @admin = users(:one)   # admin of both hubs
    @member = users(:two)  # member of Wallonie
    @nova = User.nova

    @project = Project.create!(hub: @wallonie, name: "Forêt-jardin Yvoir", kind: "circle", creator: @admin)
    @other_project = Project.create!(hub: @catalunya, name: "Bosc Català", kind: "circle", creator: @admin)
  end

  def event!(hub:, project: nil, created_at: Time.current, input: 1000, output: 500, web_search: 0)
    NovaUsageEvent.create!(hub: hub, project: project, user: @admin, model: NovaBrain::MODEL,
                           input_tokens: input, output_tokens: output, turns: 1,
                           web_search_requests: web_search,
                           cost_usd: NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: input, output_tokens: output,
                                                          web_search_requests: web_search),
                           created_at: created_at)
  end

  test "an admin sees the Nova usage view with the hub's consumption" do
    event!(hub: @wallonie, project: @project)
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    get adminland_nova_usage_path
    assert_response :success
    assert_select "h1", /Nova/
    assert_match @project.name, @response.body
  end

  # ISC-624 — Adminland dit la vérité sur ce que le web de Nova coûte : la
  # colonne « Recherches web » existe et porte le compte de la période.
  test "the web searches column shows the period's count" do
    event!(hub: @wallonie, project: @project, web_search: 7)
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    get adminland_nova_usage_path
    assert_response :success
    assert_select "#nova-usage-by-project th", text: I18n.t("ui.nova_usage_recherches_web")
    assert_select "#nova-usage-by-project tbody tr td", text: "7"
    # Les totaux existants ne bougent pas : les recherches ne sont PAS des tokens.
    assert_select "#nova-usage-by-project tbody tr td", text: "1 500"
  end

  # ISC-114 — another hub's consumption never leaks.
  test "consumption from another hub is not shown" do
    event!(hub: @catalunya, project: @other_project)
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    get adminland_nova_usage_path
    assert_response :success
    refute_match @other_project.name, @response.body
  end

  # ISC-115 — non-admin members are refused.
  test "a non-admin member is redirected away" do
    sign_in_as @member
    post switch_hub_path(@wallonie)

    get adminland_nova_usage_path
    assert_redirected_to root_path
  end

  # ISC-109 — the date filter restricts the totals.
  test "the date filter excludes events outside the range" do
    event!(hub: @wallonie, project: @project, created_at: 2.days.ago)
    old_project = Project.create!(hub: @wallonie, name: "Vieux chantier", kind: "circle", creator: @admin)
    event!(hub: @wallonie, project: old_project, created_at: 90.days.ago)

    sign_in_as @admin
    post switch_hub_path(@wallonie)

    get adminland_nova_usage_path(start_date: 7.days.ago.to_date.iso8601, end_date: Date.current.iso8601)
    assert_response :success
    # Scope to the per-project breakdown (the header nav also lists projects).
    assert_select "#nova-usage-by-project td", text: @project.name
    assert_select "#nova-usage-by-project td", text: old_project.name, count: 0
  end
end
