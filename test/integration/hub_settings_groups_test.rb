require "test_helper"

# #874 — les groupes d'utilisateurs dans les Paramètres du hub : le déplacement
# de l'écran, et les trois défauts fonctionnels qui voyagent avec (formulaire
# sans bouton, pas de renommage, ajout unitaire).
class HubSettingsGroupsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    @membre = users(:two)
    @admin.update!(full_name: "Michael Brasseur")
    @membre.update!(full_name: "Maïlys Vanloo")
    @tiers = User.create!(email_address: "mohammad-874@terranova.test", full_name: "Mohammad Weberling",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }

    sign_in_as @admin
    post switch_hub_path(@hub)
    @groupe = @hub.groups.create!(name: "Cercle Design")
  end

  # ── A — l'écran a déménagé, sans laisser de lien mort ──────────────────────

  # L'écran est en React : la page v1 y redirige, et c'est l'API qui dit ce qu'il affiche
  # (les groupes du hub, leurs membres : `api_my_hub_reglages_test`, « Groupes : … »).
  test "la page v1 redirige vers l'écran React des groupes" do
    get hub_settings_groups_path
    assert_redirected_to "/app/hub/reglages/groupes"
  end

  test "l'ancienne URL d'Adminland redirige au lieu de mourir" do
    get "/adminland/groups"
    assert_redirected_to "/hub_settings/groups"
  end

  test "le tableau de bord des Paramètres du hub y mène, celui d'Adminland non" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-groups-link][href=?]", "/app/hub/reglages/groupes", 1

    # Adminland est en React et redirige : aucune carte Groupes n'y est servie par la v1.
    get adminland_root_path
    assert_redirected_to "/app/hub/settings/adminland"
  end

  test "un membre non admin n'entre pas" do
    sign_in_as @membre
    post switch_hub_path(@hub)
    get hub_settings_groups_path
    assert_redirected_to root_path
  end

  test "le modèle Group n'a pas bougé — il reste scopé au hub" do
    assert_equal :hub, Group.scope_regime_value if Group.respond_to?(:scope_regime_value)
    etranger = @autre_hub.groups.create!(name: "Cercle Design") # même nom, autre hub : permis
    assert etranger.persisted?, "l'unicité est [hub_id, name], pas globale"
    get "/api/v1/my/hub/reglages/groupes"
    ids = JSON.parse(response.body)["hub_reglages_groupes"]["groupes"].map { |g| g["id"] }
    assert_includes ids, @groupe.id
    assert_not_includes ids, etranger.id, "aucun groupe d'un autre hub à l'écran"
  end

  # ── B + C — le bouton qui manquait, et l'ajout en LOT ──────────────────────

  test "on ajoute TROIS personnes en une seule requête" do
    troisieme = User.create!(email_address: "nadia-874@terranova.test", full_name: "Nadia Nouvelle",
                             kind: "human", password: "password")
    Membership.find_or_create_by!(user: troisieme, hub: @hub) { |m| m.role = "member" }

    assert_difference -> { @groupe.users.count }, 3 do
      post add_members_hub_settings_group_path(@groupe),
           params: { user_ids: [ @membre.id, @tiers.id, troisieme.id ] }
    end
    assert_redirected_to hub_settings_groups_path
  end

  test "réajouter quelqu'un déjà membre ne double rien et ne lève rien" do
    @groupe.users << @membre

    assert_no_difference -> { @groupe.users.count } do
      post add_members_hub_settings_group_path(@groupe), params: { user_ids: [ @membre.id ] }
    end
    assert_response :redirect
    assert_equal 1, @groupe.group_memberships.where(user: @membre).count
  end

  test "un identifiant d'un autre hub est refusé" do
    etranger = User.create!(email_address: "cat-874@terranova.test", full_name: "Carla Catalunya",
                            kind: "human", password: "password")
    Membership.find_or_create_by!(user: etranger, hub: @autre_hub) { |m| m.role = "member" }

    assert_no_difference -> { @groupe.users.count } do
      post add_members_hub_settings_group_path(@groupe), params: { user_ids: [ etranger.id ] }
    end
    assert_not_nil flash[:alert]
  end

  test "un échec partiel laisse passer les valides et NOMME ce qui a été ignoré" do
    etranger = User.create!(email_address: "cat2-874@terranova.test", full_name: "Carla Catalunya",
                            kind: "human", password: "password")
    Membership.find_or_create_by!(user: etranger, hub: @autre_hub) { |m| m.role = "member" }

    assert_difference -> { @groupe.users.count }, 2 do
      post add_members_hub_settings_group_path(@groupe),
           params: { user_ids: [ @membre.id, etranger.id, @tiers.id ] }
    end
    assert_match etranger.id.to_s, flash[:alert].to_s, "l'ignoré est nommé, pas avalé"
  end

  test "un lot vide le dit au lieu de faire semblant" do
    post add_members_hub_settings_group_path(@groupe), params: { user_ids: [] }
    assert_not_nil flash[:alert]
  end

  # ── D — le renommage ──────────────────────────────────────────────────────

  test "renommer un groupe conserve ses membres, et la poignée suit" do
    @groupe.users << [ @membre, @tiers ]
    assert_equal "cercle-design", @groupe.handle

    patch hub_settings_group_path(@groupe), params: { group: { name: "Cercle Conception" } }
    assert_redirected_to hub_settings_groups_path
    @groupe.reload
    assert_equal "Cercle Conception", @groupe.name
    assert_equal "cercle-conception", @groupe.handle, "la poignée de mention suit le nom"
    assert_equal 2, @groupe.users.count, "renommer ne perd aucun membre"
  end

  test "un nom déjà pris dans le hub est refusé, lisiblement" do
    @hub.groups.create!(name: "Cercle Pépinière")
    patch hub_settings_group_path(@groupe), params: { group: { name: "Cercle Pépinière" } }
    assert_redirected_to hub_settings_groups_path
    assert_not_nil flash[:alert]
    assert_equal "Cercle Design", @groupe.reload.name
  end

  test "une @mention de groupe marche encore APRÈS renommage" do
    projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @admin)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @admin)
    message = Recording.compose!(bucket: projet, creator: @admin, parent: board.root_recording,
                                 recordable: Message.new, title: "Sujet")
    @groupe.users << @membre
    projet.project_memberships.find_or_create_by!(user: @membre)

    patch hub_settings_group_path(@groupe), params: { group: { name: "Équipe Verte" } }

    assert_difference -> { Notification.where(recipient: @membre, kind: "mention").count }, 1 do
      post message_comments_path(message), params: { comment: { body: "Coucou @équipe-verte, à lire !" } }
    end
  end

  # ── Ce qui marchait continue de marcher ───────────────────────────────────

  test "retirer une personne et supprimer un groupe fonctionnent toujours" do
    @groupe.users << @membre
    assert_difference -> { @groupe.users.count }, -1 do
      delete remove_member_hub_settings_group_path(@groupe, user_id: @membre.id)
    end

    assert_difference -> { @hub.groups.count }, -1 do
      delete hub_settings_group_path(@groupe)
    end
  end

  test "créer un groupe depuis le nouvel écran" do
    assert_difference -> { @hub.groups.count }, 1 do
      post hub_settings_groups_path, params: { group: { name: "Cercle Pépinière" } }
    end
    assert_redirected_to hub_settings_groups_path
  end
end
