require "test_helper"

# #1025 — CE QUE LA BASCULE DU HUB EMPORTE, et ce qu'elle n'emporte pas.
#
# Désactiver un type vaut l'équivalent PAR HUB des deux constantes de `Tool` à
# la fois. Un seul des deux effets ne désactiverait rien :
#
#   — masquer sans fermer la porte laisserait le réinstaller aussitôt ;
#   — fermer la porte sans masquer laisserait l'outil dans les quarante projets
#     qui l'ont déjà, et « désactiver » n'aurait rien désactivé.
#
# Et par-dessus les deux, la doctrine du 2026-08-03 : MASQUER N'EST PAS
# SUPPRIMER. Le test d'aller-retour est celui qui compte le plus.
class HubToolDisableEffectsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")

    @project = Project.create!(hub: @hub, name: "Verger outillé", kind: "circle",
                               access: "all_access", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @table = @project.install_tool!(kind: "card_table", creator: @user)
    @board = @project.install_tool!(kind: "message_board", creator: @user)
  end

  def desactive(kind) = @hub.disable_tool!(kind)
  def reactive(kind) = @hub.enable_tool!(kind)

  # ── L'effet « HIDDEN_KINDS » par hub : partout, y compris là où c'est installé

  test "désactiver retire l'outil du dock d'un projet QUI L'AVAIT DÉJÀ" do
    get project_path(@project, ancienne: 1)
    assert_select "[data-tool-kind=card_table]", 1

    desactive "card_table"

    get project_path(@project, ancienne: 1)
    assert_select "[data-tool-kind=card_table]", 0, "l'outil doit quitter le dock du projet qui l'avait"
    assert_select "[data-tool-kind=message_board]", 1, "les autres outils ne bougent pas"
  end

  # La carte d'accueil passe par `Tool#shown?` (collection préchargée) et non par
  # le scope : la même règle, à l'instance. Elle doit perdre l'icône elle aussi.
  test "désactiver retire aussi les icônes de la carte d'accueil" do
    get root_path(ancienne: 1)
    before = css_select("[data-testid=card-tool-icon]").size
    assert before.positive?, "sans icône avant, le test ne prouverait rien"

    desactive "card_table"

    get root_path(ancienne: 1)
    assert_response :success
    assert_operator css_select("[data-testid=card-tool-icon]").size, :<, before
  end

  # Les onglets des réglages du projet lisent la MÊME porte : sinon il garderait une
  # bascule par projet sur un outil que le hub ne propose plus.
  test "le menu des réglages du projet ne propose plus l'outil désactivé" do
    desactive "card_table"

    get edit_project_path(@project, ancienne: 1)
    assert_select "[data-testid=?]", "tab-enabled-#{@table.id}", 0
    assert_select "[data-testid=?]", "tab-enabled-#{@board.id}", 1
  end

  # ── L'effet « UNINSTALLABLE_KINDS » par hub : la porte d'entrée se ferme

  test "désactiver retire l'outil du sélecteur d'ajout" do
    get edit_project_path(@project, ancienne: 1)
    assert_select "[data-testid=add-tool-form] option[value=card_table]", 1

    desactive "card_table"

    get edit_project_path(@project, ancienne: 1)
    assert_select "[data-testid=add-tool-form] option[value=card_table]", 0
    assert_select "[data-testid=add-tool-form] option[value=message_board]", 1
  end

  test "un POST d'installation forgé sur un type désactivé est refusé" do
    desactive "card_table"
    new = Project.create!(hub: @hub, name: "Neuf", kind: "circle", access: "all_access", creator: @user)

    assert_no_difference -> { new.tools.count } do
      post project_tools_path(new), params: { kind: "card_table" }
    end
    assert_redirected_to edit_project_path(new, anchor: "project-tabs-settings")
  end

  test "le picker de création ne propose plus l'outil désactivé" do
    desactive "card_table"

    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    form = JSON.parse(response.body)["new_project"]
    kinds = form["outils"].map { _1["kind"] }
    assert_not_includes kinds, "card_table"
    assert_includes kinds, "message_board"
  end

  # Un formulaire resté ouvert AVANT la bascule poste encore la case cochée : la
  # création la filtre, sinon le projet naîtrait avec un outil déjà éteint.
  test "un formulaire périmé n'installe pas l'outil désactivé" do
    desactive "card_table"

    post projects_path, params: { project: { name: "Sans cartes", kind: "circle" },
                                  tools: %w[card_table message_board] }
    project = Project.order(:id).last
    assert_equal "Sans cartes", project.name
    assert_not project.tools.exists?(kind: "card_table"),
      "un projet neuf ne doit pas naître équipé d'un outil que le hub vient d'éteindre"
    assert project.tools.exists?(kind: "message_board"), "le reste du picker est installé"
  end

  # ── L'URL directe

  test "l'URL directe d'un outil désactivé répond 404" do
    get card_table_path(@table.root_recording, ancienne: 1)
    assert_response :success

    desactive "card_table"

    get card_table_path(@table.root_recording, ancienne: 1)
    assert_response :not_found, "jamais une 500, jamais une page à moitié rendue"
  end

  # ── LE test qui compte le plus : MASQUER N'EST PAS SUPPRIMER

  test "aller-retour : désactiver puis réactiver rend exactement le même outil" do
    column = @table.root_recording.children.order(:position).first
    card = Recording.compose!(bucket: @project, creator: @user, parent: column,
                               recordable: Card.new, title: "Appeler le pépiniériste")

    before = {
      outil: @table.id, racine: @table.root_recording_id, colonne: column.id,
      carte: card.id, titre: card.title,
      colonnes: @table.root_recording.children.order(:position).pluck(:id, :title),
      colonne_dock: [ @table.column, @table.position ]
    }
    tools_before = Tool.count
    recordings_before = Recording.count

    desactive "card_table"

    assert_equal tools_before, Tool.count, "aucun Tool supprimé"
    assert_equal recordings_before, Recording.count, "aucun recording supprimé"
    assert_nil Recording.find(card.id).trashed_at, "aucun recording mis à la corbeille"

    reactive "card_table"

    after = @project.reload.tools.find_by(kind: "card_table")
    assert_equal before[:outil], after.id
    assert_equal before[:racine], after.root_recording_id
    assert_equal before[:colonnes], after.root_recording.children.order(:position).pluck(:id, :title)
    assert_equal [ after.column, after.position ], before[:colonne_dock],
      "même position dans le dock qu'avant"

    card.reload
    assert_equal before[:carte], card.id
    assert_equal before[:titre], card.title
    assert_equal "active", card.status

    get project_path(@project, ancienne: 1)
    assert_select "[data-tool-kind=card_table]", 1
    get card_table_path(after.root_recording, ancienne: 1)
    assert_response :success
  end

  # ── Isolation stricte

  test "la bascule d'un hub ne touche pas le hub voisin" do
    other_project = Project.create!(hub: @autre_hub, name: "Cercle catalan", kind: "circle",
                                   access: "all_access", creator: @user)
    other_project.project_memberships.find_or_create_by!(user: @user)
    other_project.install_tool!(kind: "card_table", creator: @user)

    desactive "card_table"

    post switch_hub_path(@autre_hub)
    get project_path(other_project, ancienne: 1)
    assert_response :success
    assert_select "[data-tool-kind=card_table]", 1, "aucune fuite inter-hubs"
    get edit_project_path(other_project, ancienne: 1)
    assert_select "[data-testid=add-tool-form] option[value=card_table]", 1
  end

  # ── Ce qui DÉBORDE du projet, relevé en lisant le code

  test "désactiver le Calendrier vide le calendrier du hub" do
    @project.install_tool!(kind: "schedule", creator: @user)
    assert_includes @hub.projects.with_calendar, @project

    desactive "schedule"

    Current.hub = @hub.reload
    assert_not_includes @hub.projects.with_calendar, @project,
      "`Project.with_calendar` lit `Tool.visible` : le calendrier du hub se vide"
  ensure
    Current.hub = nil
  end

  test "désactiver le Chat n'abonne plus d'office les nouveaux arrivants" do
    channel = @project.install_tool!(kind: "campfire", creator: @user).root_recording

    # Le contrôle : Chat actif, arriver dans le projet abonne au salon.
    witness = users(:two)
    @project.project_memberships.create!(user: witness)
    assert Subscription.exists?(subscribable: channel, user_id: witness.id),
      "sans cet abonnement d'office, le test suivant ne prouverait rien"

    desactive "campfire"

    other = Project.create!(hub: @hub, name: "Second cercle", kind: "circle",
                            access: "all_access", creator: @user)
    second_channel = other.install_tool!(kind: "campfire", creator: @user).root_recording
    other.project_memberships.create!(user: witness)

    assert_not Subscription.exists?(subscribable: second_channel, user_id: witness.id),
      "un salon que le hub ne propose plus n'abonne plus personne d'office"
    assert Subscription.exists?(subscribable: channel, user_id: witness.id),
      "les abonnements DÉJÀ posés ne sont pas effacés — éteindre n'efface rien"
  end

  # ── L'API

  test "l'API refuse d'installer un type désactivé avec 422 tool_not_installable" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    new = Project.create!(hub: @hub, name: "Neuf API", kind: "circle", access: "all_access", creator: @user)

    desactive "card_table"

    assert_no_difference -> { new.tools.count } do
      post "/api/v1/projects/#{new.id}/tools", params: { kind: "card_table" }, headers: auth
    end
    assert_response :unprocessable_content
    assert_equal "tool_not_installable", response.parsed_body.dig("error", "code")
    assert_not_includes response.parsed_body.dig("error", "installable"), "card_table"
  end

  test "l'API installe encore ce que le hub propose" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    new = Project.create!(hub: @hub, name: "Neuf API 2", kind: "circle", access: "all_access", creator: @user)

    desactive "card_table"

    post "/api/v1/projects/#{new.id}/tools", params: { kind: "todoset" }, headers: auth
    assert_response :created
  end
end
