require "test_helper"

# #875 — le partage de responsabilité entre Adminland et les Paramètres du hub.
#
#   Ce qui concerne UN hub vit dans /hub_settings.
#   Ce qui traverse LES hubs vit dans /adminland.
#
# Le risque d'un déménagement n'est pas qu'il casse : c'est qu'il PERDE UNE GARDE
# en chemin. Les tests d'accès sont donc exécutés sur les NOUVELLES adresses,
# une par une, et pas seulement adaptés.
class AdminlandMultihubSplitTest < ActionDispatch::IntegrationTest
  # Les écrans descendus, à leur nouvelle adresse.
  def lowered_screens
    [ hub_settings_trash_path, hub_settings_projects_path, hub_settings_templates_path,
      hub_settings_todolist_templates_path, hub_settings_tools_path,
      hub_settings_message_categories_path, hub_settings_new_reassignment_path,
      hub_settings_exports_path, hub_settings_groups_path ]
  end

  # Les anciennes adresses, qui ne doivent JAMAIS répondre 404 : elles ont
  # circulé par courriel et par signet.
  FORMER = {
    "/adminland/trash" => "/hub_settings/trash",
    "/adminland/projects" => "/hub_settings/projects",
    "/adminland/templates" => "/hub_settings/templates",
    "/adminland/templates/archived" => "/hub_settings/templates/archived",
    "/adminland/todolist_templates" => "/hub_settings/todolist_templates",
    "/adminland/tool_names" => "/hub_settings/tools",
    "/adminland/message_categories" => "/hub_settings/message_categories",
    "/adminland/reassignments/new" => "/hub_settings/reassignments/new",
    "/adminland/exports" => "/hub_settings/exports",
    "/adminland/groups" => "/hub_settings/groups",
    "/adminland/people" => "/hub_settings/people",
    "/adminland/poles" => "/hub_settings/poles"
  }.freeze

  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)
    @member = users(:two)
  end

  def connected(user, hub = @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  # ── Les redirections font partie du contrat ────────────────────────────────

  test "aucune ancienne adresse d'Adminland ne renvoie 404" do
    connected @admin
    FORMER.each do |former, new|
      get former
      assert_response :moved_permanently, "#{former} devrait rediriger en 301"
      assert_redirected_to new
    end
  end

  test "la conso Nova est en React : les adresses v1 y mènent, avec leur plage de dates" do
    connected @admin
    {
      "/hub_settings/nova_usage" => "/app/hub/settings/nova-usage",
      "/adminland/nova_usage" => "/app/hub/settings/nova-usage",
      "/adminland/nova_usage?start_date=2026-11-01&end_date=2026-11-30" => "/app/hub/settings/nova-usage?start_date=2026-11-01&end_date=2026-11-30"
    }.each do |former, new|
      get former
      assert_response :moved_permanently, former
      assert_redirected_to new
    end
  end

  # ── Les gardes n'ont pas été perdues en chemin ─────────────────────────────

  test "un membre non admin est refoulé de CHAQUE écran descendu" do
    connected @member
    lowered_screens.each do |path|
      get path
      assert_response :redirect, "#{path} : un non-admin ne doit pas entrer"
      assert_redirected_to root_path, path
    end
  end

  test "un membre non admin reste refoulé d'Adminland" do
    connected @member
    [ adminland_root_path, adminland_nova_usage_path, adminland_new_people_merge_path ].each do |path|
      get path
      assert_response :redirect, path
    end
  end

  test "l'isolation tient : un admin ne voit que le hub COURANT" do
    foreign = Project.create!(hub: @other_hub, name: "Projet catalan", kind: "circle", creator: @admin)
    here = Project.create!(hub: @hub, name: "Projet wallon", kind: "circle", creator: @admin)
    Membership.find_or_create_by!(user: @admin, hub: @other_hub) { |m| m.role = "admin" }

    connected @admin, @hub
    # La liste des projets est en React (la page v1 redirige) : c'est l'API qu'elle lit.
    get "/api/v1/my/hub/settings/projects"
    assert_response :success
    p = JSON.parse(response.body)["hub_settings_projects"]
    names = (p["opened"] + p["invitation"] + p["archives"]).map { |x| x["name"] }
    assert_includes names, here.name
    assert_not_includes names, foreign.name, "aucune donnée d'un autre hub ne fuit"
  end

  # ── Le tri, et les liens ───────────────────────────────────────────────────

  # Le tableau de bord d'Adminland est en React (`/app/hub/settings/adminland`) : son
  # contenu (les chiffres, les administrateurs, la porte du réseau) est prouvé par
  # `api_my_hub_settings_test` et par vitest ; l'adresse v1 y mène.
  test "le tableau de bord d'Adminland redirige vers l'écran React" do
    connected @admin
    get adminland_root_path
    assert_redirected_to "/app/hub/settings/adminland"
  end

  test "le tableau de bord des Paramètres du hub mène à tout ce qui est descendu" do
    connected @admin
    get hub_settings_root_path(ancienne: 1)
    assert_response :success

    { "hub-settings-projects-link" => "/app/hub/settings/projects",
      "hub-settings-templates-link" => "/app/hub/settings/templates",
      "hub-settings-todolist-templates-link" => "/app/hub/settings/list-templates",
      "hub-settings-trash-link" => "/app/hub/settings/trash",
      "hub-settings-message-categories-link" => "/app/hub/settings/message-categories",
      "hub-settings-tools-link" => "/app/hub/settings/tools",
      "hub-settings-reassign-link" => "/app/hub/settings/reassign",
      "hub-settings-exports-link" => "/app/hub/settings/exports",
      "hub-settings-groups-link" => "/app/hub/settings/groups" }.each do |landmark, path|
      assert_select "[data-testid=#{landmark}][href=?]", path, 1, landmark
    end
    # …et plus vers la conso Nova, qui est montée.
    assert_select "a[href=?]", adminland_nova_usage_path, 0
  end

  test "aucun lien de l'interface ne pointe vers une route disparue" do
    connected @admin
    gone = %w[/adminland/trash /adminland/projects /adminland/templates
                   /adminland/todolist_templates /adminland/tool_names
                   /adminland/message_categories /adminland/reassignments/new
                   /adminland/exports /adminland/groups /hub_settings/nova_usage]

    [ root_path(ancienne: 1), hub_settings_root_path(ancienne: 1) ].each do |page|
      get page
      assert_response :success
      gone.each do |dead|
        assert_select "a[href=?]", dead, 0, "#{page} pointe encore vers #{dead}"
      end
    end
  end

  # ── Le critère de tri est ÉCRIT, pour que le prochain écran se range seul ──

  test "le critère de tri est écrit dans les deux BaseController" do
    [ "app/controllers/adminland/base_controller.rb",
      "app/controllers/hub_settings/base_controller.rb" ].each do |path|
      src = Rails.root.join(path).read
      assert_match(/UN hub/, src, "#{path} : le critère de tri n'y est pas écrit")
      assert_match(/hubs/, src, path)
    end
  end

  # ── people_merges reste dans Adminland, et c'est un choix ─────────────────

  test "people_merges reste dans Adminland — un User est GLOBAL" do
    connected @admin
    get adminland_new_people_merge_path(ancienne: 1)
    assert_response :success
    src = Rails.root.join("app/controllers/adminland/base_controller.rb").read
    assert_match(/people_merges/, src, "la raison de le garder ici doit être écrite")
  end
end
