require "test_helper"

# « Rename project tools » — leur écran d'Adminland, relevé le 2026-08-02 :
# « Change the default project tool names here. If you prefer "Announcements"
# over "Message Board", for instance, rename the tool and the new name will be
# used moving forward. **Changes won't affect existing projects and templates.** »
#
# Chez nous, le nom d'un outil venait d'une clé i18n figée : un hub qui appelle
# ses annonces autrement devait renommer l'outil projet par projet, à la main.
#
# #1025 — l'écran a pris son second geste : ACTIVER / DÉSACTIVER un type d'outil
# pour ce hub. Les deux règles ne disent pas la même chose et les tests le
# séparent : le NOM vaut pour les prochains projets, la BASCULE vaut tout de
# suite et partout, y compris là où l'outil est déjà installé.
class HubSettingsToolsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
  end

  test "le nom choisi vaut pour les prochains projets" do
    patch hub_settings_tools_path, params: { kind: "message_board", name: "Annonces" }
    assert_redirected_to hub_settings_tools_path

    # `@hub` en mémoire ne sait rien de ce que la requête vient d'écrire : c'est
    # l'objet du TEST, pas celui du serveur. Dans l'app, chaque requête charge un
    # hub frais.
    projet = Project.create!(hub: @hub.reload, name: "Nouveau", kind: "circle", creator: @user)
    outil = projet.install_tool!(kind: "message_board", creator: @user)

    assert_equal "Annonces", outil.root_recording.title
  end

  # LA règle de leur écran. Renommer une intention n'a pas à réécrire l'histoire.
  test "un projet déjà créé garde le nom qu'il avait" do
    ancien = Project.create!(hub: @hub, name: "Ancien", kind: "circle", creator: @user)
    outil = ancien.install_tool!(kind: "message_board", creator: @user)
    nom_dorigine = outil.root_recording.title

    patch hub_settings_tools_path, params: { kind: "message_board", name: "Annonces" }

    assert_equal nom_dorigine, outil.root_recording.reload.title,
      "« Changes won't affect existing projects » — c'est écrit sur leur écran"
  end

  # Une case vidée doit EFFACER la personnalisation, pas enregistrer une chaîne
  # vide : sans ça l'outil s'appellerait « » et le défaut ne reviendrait jamais.
  test "vider la case rend le nom d'origine" do
    patch hub_settings_tools_path, params: { kind: "vault", name: "Le coffre" }
    assert_equal "Le coffre", @hub.reload.tool_name_for("vault")

    patch hub_settings_tools_path, params: { kind: "vault", name: "   " }
    @hub.reload
    assert_equal @hub.default_tool_name_for("vault"), @hub.tool_name_for("vault")
    # Sur la CLÉ, pas sur `present?` : une chaîne vide n'est pas « présente » non
    # plus, si bien qu'une assertion sur `custom_tool_name?` passait avec les deux
    # implémentations. Elle ne prouvait rien. Ce qu'on veut, c'est que le hash ne
    # collectionne pas une entrée vide par outil renommé puis remis à zéro.
    assert_not @hub.custom_tool_names.key?("vault"),
      "la clé doit disparaître du hash, pas y rester avec une chaîne vide"
  end

  test "un type d'outil inconnu est refusé" do
    assert_raises(ArgumentError) { @hub.rename_tool!("licorne", "Licorne") }
  end

  test "aucune fuite entre hubs" do
    @hub.rename_tool!("message_board", "Annonces")

    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @user)
    outil = cat.install_tool!(kind: "message_board", creator: @user)

    assert_equal hubs(:catalunya).default_tool_name_for("message_board"), outil.root_recording.title,
      "le nom d'un hub ne déborde pas sur un autre"
  end

  test "un membre ordinaire n'accède pas à l'écran" do
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get hub_settings_tools_path
    assert_redirected_to root_path
  end

  test "Adminland mène à l'écran" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-tools-link]", 1 do |noeuds|
      assert_equal "/app/hub/reglages/outils", noeuds.first["href"]
    end
  end

  # ── #1025 — LA BASCULE ─────────────────────────────────────────────────────

  # L'écran a déménagé, mais l'ancienne adresse a circulé par signet : elle
  # redirige, elle ne rend pas 404 (même patron que les écrans descendus
  # d'Adminland, #874/#875).
  test "l'ancienne adresse redirige vers l'écran des outils" do
    get "/hub_settings/tool_names"
    assert_response :moved_permanently
    assert_redirected_to "/hub_settings/tools"

    get "/adminland/tool_names"
    assert_response :moved_permanently
    assert_redirected_to "/hub_settings/tools"
  end

  test "un type non basculable posté à la main est refusé" do
    patch hub_settings_toggle_tool_path("palette"), params: { enabled: "0" }
    assert_response :bad_request
    assert_equal [], @hub.reload.disabled_tools
  end

  test "un membre ordinaire ne bascule rien" do
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    patch hub_settings_toggle_tool_path("card_table"), params: { enabled: "0" }
    assert_redirected_to root_path
    assert_equal [], @hub.reload.disabled_tools, "un POST forgé ne doit rien écrire"
  end

  # L'écran des outils est en React : la page v1 redirige, la lecture est celle de l'API
  # (`/api/v1/my/hub/reglages/outils`), que l'écran affiche tel quel.
  test "la page v1 redirige vers l'écran React des outils" do
    get hub_settings_tools_path
    assert_redirected_to "/app/hub/reglages/outils"
  end

  test "la bascule posée par la v1 change l'état que l'écran lit, et le retour le rétablit" do
    etat = lambda do
      get "/api/v1/my/hub/reglages/outils"
      JSON.parse(response.body)["hub_reglages_outils"]["outils"].find { |o| o["cle"] == "card_table" }["actif"]
    end
    assert etat.call, "card_table est actif par défaut"

    patch hub_settings_toggle_tool_path("card_table"), params: { enabled: "0" }
    assert_redirected_to hub_settings_tools_path
    assert @hub.reload.tool_disabled?("card_table")
    assert_equal false, etat.call

    patch hub_settings_toggle_tool_path("card_table"), params: { enabled: "1" }
    assert_not @hub.reload.tool_disabled?("card_table")
    assert etat.call
  end
end
