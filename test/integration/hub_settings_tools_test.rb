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

  # L'écran liste TOUS les types installables, et chacun affiche son nom
  # d'origine : sans lui, on ne sait pas à quoi l'on revient en vidant la case.
  test "l'écran liste chaque type d'outil avec son nom d'origine" do
    get hub_settings_tools_path
    assert_response :success

    assert_select "[data-testid=tool-name-row]", Tool::KINDS.size
    Tool::KINDS.each do |kind|
      assert_select "[data-testid=?]", "tool-name-#{kind}", 1
      assert_select "[data-testid=?]", "tool-name-default-#{kind}", 1
    end
  end

  test "le nom personnalisé revient dans le champ" do
    @hub.rename_tool!("campfire", "Le feu de camp")

    get hub_settings_tools_path
    assert_select "[data-testid=tool-name-campfire][value=?]", "Le feu de camp"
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
    get hub_settings_root_path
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

  test "chaque type basculable porte une bascule et son compteur d'usage" do
    get hub_settings_tools_path
    assert_response :success

    Tool.togglable_kinds.each do |kind|
      assert_select "[data-testid=?]", "hub-tool-toggle-#{kind}", 1, "bascule manquante pour #{kind}"
      assert_select "[data-testid=?]", "hub-tool-usage-#{kind}", 1, "compteur manquant pour #{kind}"
    end
  end

  # « leur offrir une commande sans effet serait un bouton qui ment » : les types
  # posés à la demande par un outil métier restent renommables, sans bascule, et
  # l'écran dit pourquoi.
  test "les types non installables n'ont pas de bascule et l'écran dit pourquoi" do
    get hub_settings_tools_path

    Tool::UNINSTALLABLE_KINDS.each do |kind|
      assert_select "[data-testid=?]", "hub-tool-toggle-#{kind}", 0, "#{kind} ne doit pas porter de bascule"
      assert_select "[data-testid=?]", "hub-tool-locked-#{kind}", 1, "#{kind} doit dire pourquoi"
      assert_select "[data-testid=?]", "tool-name-#{kind}", 1, "#{kind} reste renommable"
    end
  end

  test "le compteur annonce la portée du geste avant le clic" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    projet.install_tool!(kind: "card_table", creator: @user)

    get hub_settings_tools_path
    attendu = @hub.projects_using_tool_counts.fetch("card_table", 0)
    assert attendu.positive?, "le projet qu'on vient d'outiller doit compter"
    assert_select "[data-testid=hub-tool-usage-card_table]", text: /#{attendu}/
  end

  # ISC-868 — ce qui déborde du projet est NOMMÉ. Désactiver le Calendrier vide
  # le calendrier du hub (`Project.with_calendar` lit `Tool.visible`).
  test "l'écran nomme les conséquences qui débordent du projet" do
    get hub_settings_tools_path

    assert_select "[data-testid=hub-tool-consequence-schedule]", 1
    assert_select "[data-testid=hub-tool-consequence-campfire]", 1
    assert_select "[data-testid=hub-tool-consequence-card_table]", 0,
      "un outil sans conséquence hors projet ne doit pas en inventer une"
  end

  test "la bascule change l'état affiché" do
    patch hub_settings_toggle_tool_path("card_table"), params: { enabled: "0" }
    assert_redirected_to hub_settings_tools_path
    assert @hub.reload.tool_disabled?("card_table")

    get hub_settings_tools_path
    assert_select "[data-testid=hub-tool-state-card_table]", text: I18n.t("ui.tools_state_disabled")

    patch hub_settings_toggle_tool_path("card_table"), params: { enabled: "1" }
    assert_not @hub.reload.tool_disabled?("card_table")
    get hub_settings_tools_path
    assert_select "[data-testid=hub-tool-state-card_table]", text: I18n.t("ui.tools_state_active")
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

  test "card_table est actif par défaut à l'écran" do
    get hub_settings_tools_path
    assert_select "[data-testid=hub-tool-state-card_table]", text: I18n.t("ui.tools_state_active"),
      count: 1
  end
end
