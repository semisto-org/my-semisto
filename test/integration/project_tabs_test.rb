require "test_helper"

# 2026-10-28 (Michael) — LES ONGLETS DU PROJET. La page du projet ne pose plus
# de cartes d'outils : on navigue par onglets (« Activité », puis chaque outil
# dans l'ordre réglé). L'ordre, l'affichage et le nom se règlent dans
# « Réglages du projet », où vivent aussi le pôle et l'image ; le dossier
# reste au ···.
class ProjectTabsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger à onglets", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", creator: @user)
    @todos = @project.install_tool!(kind: "todoset", creator: @user)
    # Le Calendrier n'a plus d'onglet (`Tool::OFF_TAB_KINDS`, 2026-10-29) :
    # le troisième onglet est un Docs et fichiers.
    @calendar = @project.install_tool!(kind: "vault", creator: @user)
  end

  def onglets
    css_select("[data-testid=project-tabs] a").map { |a| a["data-testid"] }
  end

  test "la page du projet rend « Activité » puis les outils, dans l'ordre, sans grille" do
    get project_path(@project, ancienne: 1)
    assert_response :success

    assert_equal [ "project-tab-activity", "project-tab-#{@board.id}", "project-tab-#{@todos.id}", "project-tab-#{@calendar.id}" ], onglets
    assert_select "a[data-testid=project-tab-activity][aria-current=page]", text: I18n.t("ui.projet_onglet_activite")
    assert_select "a[data-testid=project-tab-#{@todos.id}][href=?]", todoset_path(@todos.root_recording)
    assert_select ".tn-tools-grid", 0
    assert_select "#projet-activite", 1
  end

  test "la page d'un outil porte le même en-tête, son onglet courant" do
    get todoset_path(@todos.root_recording, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=project-header] a[data-testid=project-header-title][href=?]", project_path(@project), text: "Verger à onglets"
    assert_select "a[data-testid=project-tab-#{@todos.id}][aria-current=page]", 1
    assert_select "a[data-testid=project-tab-activity]:not([aria-current])", 1
  end

  test "une page d'élément (pas la racine d'un outil) n'a pas les onglets" do
    liste = Recording.compose!(bucket: @project, creator: @user, parent: @todos.root_recording,
                               recordable: Todolist.new, title: "Plantations")
    get todolist_path(liste, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-tabs]", 0
  end

  test "les réglages posent l'ordre, le nom et l'affichage des onglets en un enregistrement" do
    patch project_path(@project), params: {
      project: { name: "Verger à onglets" },
      tabs: {
        @board.id.to_s => { position: "2", name: "", enabled: "1" },
        @todos.id.to_s => { position: "1", name: "", enabled: "0" },
        @calendar.id.to_s => { position: "0", name: "Archives du verger", enabled: "1" }
      }
    }
    assert_redirected_to project_path(@project)

    assert_equal "Archives du verger", @calendar.reload.display_name
    assert_equal "Archives du verger", @calendar.root_recording.reload.title, "la page de l'outil porte le nom de son onglet"
    assert_not @todos.reload.enabled

    get project_path(@project, ancienne: 1)
    assert_equal [ "project-tab-activity", "project-tab-#{@calendar.id}", "project-tab-#{@board.id}" ], onglets
    assert_select "a[data-testid=project-tab-#{@calendar.id}]", text: "Archives du verger"
  end

  test "un nom vidé retombe sur le nom par défaut" do
    @board.update!(name: "Annonces du verger")
    patch project_path(@project), params: { project: { name: @project.name }, tabs: { @board.id.to_s => { position: "0", name: "", enabled: "1" } } }

    assert_nil @board.reload.name
    assert_equal @hub.tool_name_for("message_board"), @board.display_name
  end

  test "un onglet d'un autre projet ne se règle pas d'ici" do
    autre = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @user)
    etranger = autre.install_tool!(kind: "vault", creator: @user)

    patch project_path(@project), params: { project: { name: @project.name }, tabs: { etranger.id.to_s => { position: "0", name: "Piraté", enabled: "0" } } }
    assert_redirected_to project_path(@project)
    assert etranger.reload.enabled
    assert_nil etranger.name
  end

  test "les réglages portent les onglets, le pôle et l'image ; le ··· garde le dossier" do
    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    [ @board, @todos, @calendar ].each do |tool|
      assert_select "[data-testid=tab-row-#{tool.id}] input[name=?]", "tabs[#{tool.id}][name]"
      assert_select "[data-testid=tab-row-#{tool.id}] input[type=checkbox][name=?]", "tabs[#{tool.id}][enabled]"
      assert_select "[data-testid=tab-row-#{tool.id}] input[type=hidden][name=?]", "tabs[#{tool.id}][position]"
    end
    assert_select "[data-testid=project-icon-input]", 1

    get project_path(@project, ancienne: 1)
    menu = css_select("[data-testid=project-settings-menu]").first
    assert menu.css("select[name='project[folder_id]']").any?, "le dossier reste dans le menu du projet"
    assert menu.css("select[name='project[pole_id]']").none?, "le pôle est parti dans les réglages"
    assert menu.css("[data-testid=project-icon-input]").none?, "l'image est partie dans les réglages"
    assert menu.css("[data-testid^=tool-toggle-]").none?, "les bascules d'outils sont parties dans les réglages"
  end

  test "le pôle se choisit dans les réglages" do
    pole = @hub.poles.where(enabled: true).first || @hub.poles.create!(label: "Design Lab", enabled: true, position: 0)
    pole.update!(enabled: true) unless pole.enabled

    get edit_project_path(@project, ancienne: 1)
    assert_select "select[name='project[pole_id]'] option[value='#{pole.id}']", 1

    patch project_path(@project), params: { project: { pole_id: pole.id } }
    assert_equal pole, @project.reload.pole
  end

  test "ajouter un outil depuis les réglages y ramène, et l'outil devient le dernier onglet" do
    post project_tools_path(@project), params: { kind: "card_table" }
    assert_redirected_to edit_project_path(@project, anchor: "project-tabs-settings")

    table = @project.tools.find_by!(kind: "card_table")
    get project_path(@project, ancienne: 1)
    assert_equal "project-tab-#{table.id}", onglets.last
  end

  # Les projets Academy (sessions) ne passent pas par la page de projet : leurs
  # outils n'en reçoivent pas l'en-tête.
  test "un outil d'un projet Academy ne porte pas les onglets du projet" do
    session = Project.create!(hub: @hub, name: "Session", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    board = session.install_tool!(kind: "message_board", creator: @user)

    get message_board_path(board.root_recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-tabs]", 0
  end
end
