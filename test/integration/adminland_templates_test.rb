require "test_helper"

# #111 / #133 (Basecamp art. 1094) — dedicated "Project templates" management screen
# under Adminland. Lists the hub's templates as tiles (with a ••• management menu),
# creates a new template from an in-grid card, filters, archives/restores/trashes,
# and reuses the existing from_template path to instantiate a project. Admin-only,
# hub-scoped.
class AdminlandTemplatesTest < ActionDispatch::IntegrationTest
  setup do
    @admin  = users(:one) # admin in wallonie
    @member = users(:two) # member in wallonie
    @hub    = hubs(:wallonie)
    @other  = hubs(:catalunya)

    @wal_template = Project.create!(hub: @hub, name: "Type : Formation 2j", kind: "academy",
                                    creator: @admin, is_template: true)
    @cat_template = Project.create!(hub: @other, name: "Plantilla Catalana", kind: "circle",
                                    creator: @admin, is_template: true)
  end

  test "the templates screen is admin-only" do
    sign_in_as @member
    post switch_hub_path(@hub)
    get hub_settings_templates_path
    assert_redirected_to root_path
  end

  test "lists only the current hub's templates as tiles (isolation)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_templates_path
    assert_response :success
    assert_select "[data-testid=templates-index]"
    assert_select "[data-testid=template-tile]", 1
    assert_match "Type : Formation 2j", response.body
    assert_no_match(/Plantilla Catalana/, response.body)
  end

  test "the New template button creates a template in the current hub" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    assert_difference -> { @hub.projects.where(is_template: true).count }, 1 do
      post hub_settings_templates_path, params: { name: "Type : Atelier" }
    end
    assert_redirected_to hub_settings_templates_path
    created = @hub.projects.where(is_template: true).order(:created_at).last
    assert_equal "Type : Atelier", created.name
    assert created.is_template?
  end

  test "an empty name falls back to a default template name" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    post hub_settings_templates_path, params: { name: "  " }
    created = @hub.projects.where(is_template: true).order(:created_at).last
    assert_equal I18n.t("ui.templates_default_name"), created.name
  end

  test "instantiating from a tile reuses from_template and creates a project" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    assert_difference -> { @hub.projects.where(is_template: false).count }, 1 do
      post from_template_projects_path, params: { template_id: @wal_template.id, name: "Formation Mars" }
    end
    project = @hub.projects.where(is_template: false).order(:created_at).last
    assert_equal "Formation Mars", project.name
  end

  test "with no templates the grid still shows the New template card (#133)" do
    @wal_template.destroy
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_templates_path
    assert_response :success
    assert_select "[data-testid=template-tile]", 0
    assert_select "[data-testid=template-new-card]"
  end

  test "the Adminland dashboard links to the templates screen" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-templates-link]"
  end

  # ── #133 — gestion des cartes de template (menu •••, filtre, archivés) ──────

  test "the grid shows a ••• menu with the management actions per card (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_templates_path
    assert_response :success
    assert_select "[data-testid=template-menu-#{@wal_template.id}]"
    assert_select "[data-testid=template-rename-#{@wal_template.id}]"
    assert_select "[data-testid=template-duplicate-#{@wal_template.id}]"
    assert_select "[data-testid=template-archive-#{@wal_template.id}]"
    assert_select "[data-testid=template-delete-#{@wal_template.id}]"
    assert_select "[data-testid=templates-archived-link]"
  end

  test "renaming a template via the ••• menu persists (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    patch hub_settings_template_path(@wal_template), params: { template: { name: "Type : Formation 3j" } }
    assert_redirected_to hub_settings_templates_path
    assert_equal "Type : Formation 3j", @wal_template.reload.name
  end

  test "duplicating a template re-clones it as a new template (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    assert_difference -> { @hub.projects.where(is_template: true).count }, 1 do
      post duplicate_hub_settings_template_path(@wal_template)
    end
    copy = @hub.projects.where(is_template: true).order(:created_at).last
    assert_equal "Type : Formation 2j (copie)", copy.name
    assert copy.is_template?
  end

  test "archiving a template removes it from the grid and lists it under archived (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    patch archive_hub_settings_template_path(@wal_template)
    assert_redirected_to hub_settings_templates_path
    assert @wal_template.reload.archived?

    get hub_settings_templates_path
    assert_select "[data-testid=template-tile]", 0

    get archived_hub_settings_templates_path
    assert_response :success
    assert_select "[data-testid=template-archived-tile]", 1
    assert_select "[data-testid=template-restore-#{@wal_template.id}]"
  end

  test "restoring an archived template brings it back to the grid (#133)" do
    @wal_template.archive!
    sign_in_as @admin
    post switch_hub_path(@hub)
    patch restore_hub_settings_template_path(@wal_template)
    assert_equal "active", @wal_template.reload.status
    get hub_settings_templates_path
    assert_select "[data-testid=template-tile]", 1
  end

  test "deleting a template moves it to the trash (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    delete hub_settings_template_path(@wal_template)
    assert_redirected_to hub_settings_templates_path
    assert @wal_template.reload.trashed?
    get hub_settings_templates_path
    assert_select "[data-testid=template-tile]", 0
  end

  test "the filter narrows the grid by name (#133)" do
    Project.create!(hub: @hub, name: "Type : Atelier taille", kind: "circle", creator: @admin, is_template: true)
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_templates_path, params: { q: "Atelier" }
    assert_response :success
    assert_select "[data-testid=template-tile]", 1
    assert_match "Atelier taille", response.body
    assert_no_match(/Formation 2j/, response.body)
  end

  test "an archived template no longer appears in Home's Create-from-template (#133)" do
    @wal_template.project_memberships.create!(user: @admin)
    @wal_template.archive!
    sign_in_as @admin
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    assert_response :success
    assert_no_match(/Type : Formation 2j/, response.body)
  end

  test "template lifecycle actions are hub-scoped: cannot touch another hub's template (#133)" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    patch archive_hub_settings_template_path(@cat_template)
    assert_response :not_found
    assert_equal "active", @cat_template.reload.status # inchangé — isolation stricte
  end
end
