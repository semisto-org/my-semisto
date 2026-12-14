require "test_helper"

# La bascule Basecamp des outils (« Customize tools » — décision Michael,
# 2026-08-04) : on ÉTEINT un outil de la page projet, on ne le supprime pas —
# données intactes, réversible, quel que soit son contenu. Le besoin de départ
# (« un calendrier sans événement doit pouvoir être retiré ») en est un cas
# particulier, sans avoir à définir « vide » par type d'outil. La colonne
# `enabled` dormait depuis la création du modèle ; le gate unique
# `Tool.visible` l'absorbe — tout écran qui liste des outils hérite de la
# bascule sans y penser.
class ToolToggleTest < ActionDispatch::IntegrationTest
  # L'outil basculé est un Docs et fichiers : le Calendrier n'a plus d'onglet
  # (`Tool::OFF_TAB_KINDS`, 2026-10-29). Le nom `@calendar` reste celui du
  # besoin de départ.
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger outillé", kind: "circle",
                               access: "all_access", creator: @user)
    @project.project_memberships.create!(user: @user)
    @calendar = @project.install_tool!(kind: "vault", creator: @user)
    @board = @project.install_tool!(kind: "message_board", creator: @user)
  end

  test "éteindre un outil le retire des onglets du projet, le rallumer l'y remet" do
    get project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-tab-#{@calendar.id}]", 1

    patch project_tool_path(@project, @calendar), params: { tool: { enabled: false } }
    assert_redirected_to edit_project_path(@project, anchor: "project-tabs-settings")

    get project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-tab-#{@calendar.id}]", 0
    assert_select "[data-testid=project-tab-#{@board.id}]", 1

    patch project_tool_path(@project, @calendar), params: { tool: { enabled: true } }
    get project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-tab-#{@calendar.id}]", 1
  end

  test "les réglages du projet offrent la case « Afficher » pour chaque outil installé, éteint compris" do
    @calendar.update!(enabled: false)

    get edit_project_path(@project, ancienne: 1)
    assert_select "input[type=checkbox][data-testid=tab-enabled-#{@calendar.id}]:not([checked])", 1
    assert_select "input[type=checkbox][data-testid=tab-enabled-#{@board.id}][checked]", 1
  end

  # Même règle d'accès que le réagencement des tuiles : membre du projet (ou
  # admin du hub) — un membre du hub étranger au projet ne bascule rien.
  test "un non-membre du projet ne bascule rien" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    patch project_tool_path(@project, @calendar), params: { tool: { enabled: false } }
    assert_response :forbidden
    assert @calendar.reload.enabled, "la bascule refusée ne doit rien changer"
  end

  test "la carte d'accueil tait les icônes d'un outil éteint" do
    @calendar.update!(enabled: false)

    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=card-tool-icon]", 1
  end

  # Doctrine des masquages (HIDDEN_KINDS, décision 2026-08-03), conservée pour
  # la bascule : rien n'est détruit, l'écran reste joignable par lien direct —
  # seul le dock de la page projet change.
  test "l'écran d'un outil éteint reste joignable en lien direct" do
    @calendar.update!(enabled: false)

    get vault_path(@calendar.root_recording, ancienne: 1)
    assert_response :success
  end

  # L'API dit l'état sans rien cacher : elle liste TOUS les outils installés,
  # chacun avec son drapeau — un client voit ce qui est éteint, il ne le perd pas.
  test "l'API expose le drapeau enabled de chaque outil" do
    @calendar.update!(enabled: false)

    tools = JSON.parse(ProjectResource.new(@project).serialize).dig("project", "tools")
    calendar_entry = tools.find { |t| t["id"] == @calendar.id }
    board_entry = tools.find { |t| t["id"] == @board.id }

    assert_equal false, calendar_entry["enabled"]
    assert_equal true, board_entry["enabled"]
  end
end
