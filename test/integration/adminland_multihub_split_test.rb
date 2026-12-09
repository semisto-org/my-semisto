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
  def ecrans_descendus
    [ hub_settings_trash_path, hub_settings_projects_path, hub_settings_templates_path,
      hub_settings_todolist_templates_path, hub_settings_tools_path,
      hub_settings_message_categories_path, hub_settings_new_reassignment_path,
      hub_settings_exports_path, hub_settings_groups_path ]
  end

  # Les anciennes adresses, qui ne doivent JAMAIS répondre 404 : elles ont
  # circulé par courriel et par signet.
  ANCIENNES = {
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
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    @membre = users(:two)
  end

  def connecte(user, hub = @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  # ── Les redirections font partie du contrat ────────────────────────────────

  test "aucune ancienne adresse d'Adminland ne renvoie 404" do
    connecte @admin
    ANCIENNES.each do |ancienne, nouvelle|
      get ancienne
      assert_response :moved_permanently, "#{ancienne} devrait rediriger en 301"
      assert_redirected_to nouvelle
    end
  end

  test "la conso Nova est en React : les adresses v1 y mènent, avec leur plage de dates" do
    connecte @admin
    {
      "/hub_settings/nova_usage" => "/app/hub/settings/nova-usage",
      "/adminland/nova_usage" => "/app/hub/settings/nova-usage",
      "/adminland/nova_usage?start_date=2026-11-01&end_date=2026-11-30" => "/app/hub/settings/nova-usage?start_date=2026-11-01&end_date=2026-11-30"
    }.each do |ancienne, nouvelle|
      get ancienne
      assert_response :moved_permanently, ancienne
      assert_redirected_to nouvelle
    end
  end

  # ── Les gardes n'ont pas été perdues en chemin ─────────────────────────────

  test "un membre non admin est refoulé de CHAQUE écran descendu" do
    connecte @membre
    ecrans_descendus.each do |chemin|
      get chemin
      assert_response :redirect, "#{chemin} : un non-admin ne doit pas entrer"
      assert_redirected_to root_path, chemin
    end
  end

  test "un membre non admin reste refoulé d'Adminland" do
    connecte @membre
    [ adminland_root_path, adminland_nova_usage_path, adminland_new_people_merge_path ].each do |chemin|
      get chemin
      assert_response :redirect, chemin
    end
  end

  test "l'isolation tient : un admin ne voit que le hub COURANT" do
    etranger = Project.create!(hub: @autre_hub, name: "Projet catalan", kind: "circle", creator: @admin)
    ici = Project.create!(hub: @hub, name: "Projet wallon", kind: "circle", creator: @admin)
    Membership.find_or_create_by!(user: @admin, hub: @autre_hub) { |m| m.role = "admin" }

    connecte @admin, @hub
    get hub_settings_projects_path
    assert_response :success
    assert_match ici.name, response.body
    assert_no_match(/#{etranger.name}/, response.body, "aucune donnée d'un autre hub ne fuit")
  end

  # ── Le tri, et les liens ───────────────────────────────────────────────────

  test "le tableau de bord d'Adminland ne montre plus que ce qui traverse les hubs" do
    connecte @admin
    get adminland_root_path
    assert_response :success

    assert_select "[data-testid=adminland-nova-usage-link][href=?]", "/app/hub/settings/nova-usage", 1
    assert_select "[data-testid=adminland-people-merge-link]", 1
    # Et plus rien de mono-hub.
    %w[adminland-trash-link adminland-projects-link adminland-templates-link
       adminland-exports-link adminland-tool-names-link adminland-message-categories-link
       adminland-reassign-link adminland-todolist-templates-link].each do |repere|
      assert_select "[data-testid=#{repere}]", 0, "#{repere} : écran mono-hub encore affiché dans Adminland"
    end
  end

  test "le tableau de bord des Paramètres du hub mène à tout ce qui est descendu" do
    connecte @admin
    get hub_settings_root_path
    assert_response :success

    { "hub-settings-projects-link" => "/app/hub/reglages/projets",
      "hub-settings-templates-link" => "/app/hub/reglages/modeles",
      "hub-settings-todolist-templates-link" => "/app/hub/reglages/modeles-listes",
      "hub-settings-trash-link" => "/app/hub/reglages/trash",
      "hub-settings-message-categories-link" => "/app/hub/reglages/categories-messages",
      "hub-settings-tools-link" => "/app/hub/reglages/outils",
      "hub-settings-reassign-link" => "/app/hub/settings/reassign",
      "hub-settings-exports-link" => "/app/hub/reglages/exports",
      "hub-settings-groups-link" => "/app/hub/reglages/groupes" }.each do |repere, chemin|
      assert_select "[data-testid=#{repere}][href=?]", chemin, 1, repere
    end
    # …et plus vers la conso Nova, qui est montée.
    assert_select "a[href=?]", adminland_nova_usage_path, 0
  end

  test "aucun lien de l'interface ne pointe vers une route disparue" do
    connecte @admin
    disparues = %w[/adminland/trash /adminland/projects /adminland/templates
                   /adminland/todolist_templates /adminland/tool_names
                   /adminland/message_categories /adminland/reassignments/new
                   /adminland/exports /adminland/groups /hub_settings/nova_usage]

    [ root_path, adminland_root_path, hub_settings_root_path ].each do |page|
      get page
      assert_response :success
      disparues.each do |morte|
        assert_select "a[href=?]", morte, 0, "#{page} pointe encore vers #{morte}"
      end
    end
  end

  # ── Le critère de tri est ÉCRIT, pour que le prochain écran se range seul ──

  test "le critère de tri est écrit dans les deux BaseController" do
    [ "app/controllers/adminland/base_controller.rb",
      "app/controllers/hub_settings/base_controller.rb" ].each do |chemin|
      src = Rails.root.join(chemin).read
      assert_match(/UN hub/, src, "#{chemin} : le critère de tri n'y est pas écrit")
      assert_match(/hubs/, src, chemin)
    end
  end

  # ── people_merges reste dans Adminland, et c'est un choix ─────────────────

  test "people_merges reste dans Adminland — un User est GLOBAL" do
    connecte @admin
    get adminland_new_people_merge_path
    assert_response :success
    src = Rails.root.join("app/controllers/adminland/base_controller.rb").read
    assert_match(/people_merges/, src, "la raison de le garder ici doit être écrite")
  end
end
