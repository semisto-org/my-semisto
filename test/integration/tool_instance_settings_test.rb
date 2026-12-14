require "test_helper"

# #808 — les gestes sur une INSTANCE d'outil. Chez Basecamp on renomme un outil
# dans CE projet (un override local, jamais le nom par défaut du hub) et on
# retire une instance surnuméraire une fois vidée. Chez nous le nom ne se posait
# qu'à l'installation, `ToolsController#update` ne permettait que `:enabled`, et
# le retrait était réservé au seul `external_link` : un « Tableau de cartes »
# ajouté par erreur restait installé pour toujours.
class ToolInstanceSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @dehors = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @dehors, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                               creator: @user, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.tools.create!(kind: "message_board", position: 0,
                                    root_recording: Recording.compose!(bucket: @project, creator: @user,
                                                                       recordable: MessageBoard.new, title: "Annonces"))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── Renommer une instance ───────────────────────────────────────────────────
  test "renommer une instance change l'onglet de CE projet, et lui seul" do
    autre = Project.create!(hub: @hub, name: "Verger sud", kind: "circle", creator: @user, access: "all_access")
    autre_outil = autre.install_tool!(kind: "message_board", creator: @user)

    patch project_tool_path(@project, @board), params: { tool: { name: "Le tableau des annonces" } }
    assert_redirected_to edit_project_path(@project, anchor: "project-tabs-settings")
    assert_equal "Le tableau des annonces", @board.reload.name

    get project_path(@project, ancienne: 1)
    assert_match "Le tableau des annonces", response.body

    # Le nom par défaut du hub n'a pas bougé — c'est un override LOCAL.
    assert_nil autre_outil.reload.name
    assert_equal @hub.tool_name_for("message_board"), autre_outil.display_name
  end

  test "vider le nom rend à l'outil le défaut du hub" do
    @board.update!(name: "Le tableau des annonces")

    patch project_tool_path(@project, @board), params: { tool: { name: "  " } }

    @board.reload
    assert_nil @board.name, "un nom vidé n'est pas une chaîne vide, c'est l'absence d'override"
    assert_equal @hub.tool_name_for("message_board"), @board.display_name
  end

  # L'écran des réglages d'une instance est celui de React (« Réglages de l'outil ») :
  # la v1 y redirige pour les outils des onglets. Le nom courant, son défaut en
  # repli et le retrait sont servis par l'API des réglages du projet.
  test "l'adresse v1 des réglages d'un outil mène à son écran React" do
    get edit_project_tool_path(@project, @board)
    assert_redirected_to "/app/projets/#{@project.id}/reglages/outils/#{@board.id}"
  end

  test "les réglages du projet donnent le nom courant et son défaut en repli" do
    reglages = ReglagesDuProjet.new(@user, @project).as_json
    outil = reglages[:outils].find { _1[:id] == @board.id }
    assert_equal "", outil[:custom_name], "un outil non renommé n'a pas de nom propre"
    assert_equal @hub.tool_name_for("message_board"), outil[:default_name]
  end

  test "les réglages du projet mènent aux réglages de chaque instance" do
    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    lien = css_select("[data-testid=tool-settings-#{@board.id}]").sole
    assert_equal edit_project_tool_path(@project, @board), lien["href"]
  end

  test "un non-membre du projet ne peut ni ouvrir les réglages ni renommer" do
    sign_in_as @dehors
    post switch_hub_path(@hub)

    get edit_project_tool_path(@project, @board)
    assert_response :forbidden

    patch project_tool_path(@project, @board), params: { tool: { name: "Détourné" } }
    assert_response :forbidden
    assert_nil @board.reload.name
  end

  # ── Retirer une instance VIDE ───────────────────────────────────────────────
  test "un tableau de messages vide se retire" do
    assert_difference -> { Tool.count }, -1 do
      delete project_tool_path(@project, @board)
    end
    assert_redirected_to edit_project_path(@project, anchor: "project-tabs-settings")
  end

  test "un tableau de messages qui porte un message ne se retire pas, et le dit" do
    Recording.compose!(bucket: @project, creator: @user, parent: @board.root_recording,
                       recordable: Message.new, title: "Point météo")

    assert_no_difference -> { Tool.count } do
      delete project_tool_path(@project, @board)
    end
    assert_redirected_to edit_project_tool_path(@project, @board)
    assert_match(/contient du travail/, flash[:alert])
  end

  # Le cas que l'issue donne en exemple. Un Tableau de cartes fraîchement
  # installé porte DÉJÀ quatre colonnes : lues comme du contenu, elles le
  # rendraient irretirable à jamais. Ce sont ses CARTES qui comptent.
  test "un tableau de cartes fraîchement installé est vide, et se retire" do
    table = @project.install_tool!(kind: "card_table", creator: @user)
    assert_equal 4, table.root_recording.children.active.count, "l'installation pose ses colonnes"
    assert table.empty?, "les colonnes d'installation ne sont pas du contenu"

    assert_difference -> { Tool.count }, -1 do
      delete project_tool_path(@project, table)
    end
  end

  test "un tableau de cartes qui porte une carte ne se retire pas" do
    table = @project.install_tool!(kind: "card_table", creator: @user)
    colonne = table.root_recording.children.active.first
    Recording.compose!(bucket: @project, creator: @user, parent: colonne,
                       recordable: Card.new, title: "Commander les tuteurs")

    assert_not table.empty?
    assert_no_difference -> { Tool.count } do
      delete project_tool_path(@project, table)
    end
    assert_match(/contient du travail/, flash[:alert])
  end

  test "les réglages du projet disent qu'un outil plein ne se retire pas" do
    assert ReglagesDuProjet.new(@user, @project).as_json[:outils].find { _1[:id] == @board.id }[:removable]

    Recording.compose!(bucket: @project, creator: @user, parent: @board.root_recording,
                       recordable: Message.new, title: "Point météo")

    assert_not ReglagesDuProjet.new(@user, @project).as_json[:outils].find { _1[:id] == @board.id }[:removable]
  end

  # ── Le lien externe ─────────────────────────────────────────────────────────
  test "un lien externe s'édite sans le recréer, et gagne une description" do
    lien = @project.install_tool!(kind: "external_link", name: "Drive", url: "https://exemple.test/a", creator: @user)

    assert_no_difference -> { Tool.count } do
      patch project_tool_path(@project, lien),
            params: { tool: { name: "Drive Semisto", url: "https://exemple.test/b",
                              description: "Les devis 2026." } }
    end

    lien.reload
    assert_equal "Drive Semisto", lien.name
    assert_equal "https://exemple.test/b", lien.url
    assert_equal "Les devis 2026.", lien.description

    get project_path(@project, ancienne: 1)
    assert_select "a[data-testid=project-tab-#{lien.id}][title=?]", "Les devis 2026.", text: /Drive Semisto/
  end

  test "la ligne d'un lien externe, dans les réglages, mène à ses réglages" do
    lien = @project.install_tool!(kind: "external_link", name: "Drive", url: "https://exemple.test/a", creator: @user)

    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=tool-settings-#{lien.id}][href=?]", edit_project_tool_path(@project, lien)
  end

  test "vider l'URL d'un lien externe est refusé, et le dit" do
    lien = @project.install_tool!(kind: "external_link", name: "Drive", url: "https://exemple.test/a", creator: @user)

    patch project_tool_path(@project, lien), params: { tool: { url: "" } }
    assert_redirected_to edit_project_tool_path(@project, lien)
    assert flash[:alert].present?, "le refus se dit plutôt que de rendre un 500"
    assert_equal "https://exemple.test/a", lien.reload.url
  end

  # Un `url` posé sur un outil métier ne veut rien dire : il ne doit pas pouvoir
  # arriver par un PATCH forgé.
  test "une URL forgée sur un outil non-lien est ignorée" do
    patch project_tool_path(@project, @board), params: { tool: { url: "https://ailleurs.test" } }
    assert_nil @board.reload.url
  end

  test "un lien externe se retire même s'il n'a pas de racine" do
    lien = @project.install_tool!(kind: "external_link", name: "Drive", url: "https://exemple.test/a", creator: @user)

    assert_difference -> { Tool.count }, -1 do
      delete project_tool_path(@project, lien)
    end
  end
end
