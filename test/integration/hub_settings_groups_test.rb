require "test_helper"

# #874 — les groupes d'utilisateurs dans les Paramètres du hub : le déplacement
# de l'écran, et les trois défauts fonctionnels qui voyagent avec (formulaire
# sans bouton, pas de renommage, ajout unitaire).
class HubSettingsGroupsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)
    @member = users(:two)
    @admin.update!(full_name: "Michael Brasseur")
    @member.update!(full_name: "Maïlys Vanloo")
    @third_party = User.create!(email_address: "mohammad-874@terranova.test", full_name: "Mohammad Weberling",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: @third_party, hub: @hub) { |m| m.role = "member" }

    sign_in_as @admin
    post switch_hub_path(@hub)
    @group = @hub.groups.create!(name: "Cercle Design")
  end

  # ── A — l'écran a déménagé, sans laisser de lien mort ──────────────────────

  # L'écran est en React : la page v1 y redirige, et c'est l'API qui dit ce qu'il affiche
  # (les groupes du hub, leurs membres : `api_my_hub_admin_settings_test`, « Groupes : … »).
  test "la page v1 redirige vers l'écran React des groupes" do
    get hub_settings_groups_path
    assert_redirected_to "/app/hub/settings/groups"
  end

  test "l'ancienne URL d'Adminland redirige au lieu de mourir" do
    get "/adminland/groups"
    assert_redirected_to "/hub_settings/groups"
  end

  test "le tableau de bord des Paramètres du hub y mène, celui d'Adminland non" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-groups-link][href=?]", "/app/hub/settings/groups", 1

    # Adminland est en React et redirige : aucune carte Groupes n'y est servie par la v1.
    get adminland_root_path
    assert_redirected_to "/app/hub/settings/adminland"
  end

  test "un membre non admin n'entre pas" do
    sign_in_as @member
    post switch_hub_path(@hub)
    get hub_settings_groups_path
    assert_redirected_to root_path
  end

  test "le modèle Group n'a pas bougé — il reste scopé au hub" do
    assert_equal :hub, Group.scope_regime_value if Group.respond_to?(:scope_regime_value)
    foreign = @other_hub.groups.create!(name: "Cercle Design") # même nom, autre hub : permis
    assert foreign.persisted?, "l'unicité est [hub_id, name], pas globale"
    get "/api/v1/my/hub/settings/groups"
    ids = JSON.parse(response.body)["hub_reglages_groupes"]["groupes"].map { |g| g["id"] }
    assert_includes ids, @group.id
    assert_not_includes ids, foreign.id, "aucun groupe d'un autre hub à l'écran"
  end

  # ── B + C — le bouton qui manquait, et l'ajout en LOT ──────────────────────

  test "on ajoute TROIS personnes en une seule requête" do
    third = User.create!(email_address: "nadia-874@terranova.test", full_name: "Nadia Nouvelle",
                             kind: "human", password: "password")
    Membership.find_or_create_by!(user: third, hub: @hub) { |m| m.role = "member" }

    assert_difference -> { @group.users.count }, 3 do
      post add_members_hub_settings_group_path(@group),
           params: { user_ids: [ @member.id, @third_party.id, third.id ] }
    end
    assert_redirected_to hub_settings_groups_path
  end

  test "réajouter quelqu'un déjà membre ne double rien et ne lève rien" do
    @group.users << @member

    assert_no_difference -> { @group.users.count } do
      post add_members_hub_settings_group_path(@group), params: { user_ids: [ @member.id ] }
    end
    assert_response :redirect
    assert_equal 1, @group.group_memberships.where(user: @member).count
  end

  test "un identifiant d'un autre hub est refusé" do
    foreign = User.create!(email_address: "cat-874@terranova.test", full_name: "Carla Catalunya",
                            kind: "human", password: "password")
    Membership.find_or_create_by!(user: foreign, hub: @other_hub) { |m| m.role = "member" }

    assert_no_difference -> { @group.users.count } do
      post add_members_hub_settings_group_path(@group), params: { user_ids: [ foreign.id ] }
    end
    assert_not_nil flash[:alert]
  end

  test "un échec partiel laisse passer les valides et NOMME ce qui a été ignoré" do
    foreign = User.create!(email_address: "cat2-874@terranova.test", full_name: "Carla Catalunya",
                            kind: "human", password: "password")
    Membership.find_or_create_by!(user: foreign, hub: @other_hub) { |m| m.role = "member" }

    assert_difference -> { @group.users.count }, 2 do
      post add_members_hub_settings_group_path(@group),
           params: { user_ids: [ @member.id, foreign.id, @third_party.id ] }
    end
    assert_match foreign.id.to_s, flash[:alert].to_s, "l'ignoré est nommé, pas avalé"
  end

  test "un lot vide le dit au lieu de faire semblant" do
    post add_members_hub_settings_group_path(@group), params: { user_ids: [] }
    assert_not_nil flash[:alert]
  end

  # ── D — le renommage ──────────────────────────────────────────────────────

  test "renommer un groupe conserve ses membres, et la poignée suit" do
    @group.users << [ @member, @third_party ]
    assert_equal "cercle-design", @group.handle

    patch hub_settings_group_path(@group), params: { group: { name: "Cercle Conception" } }
    assert_redirected_to hub_settings_groups_path
    @group.reload
    assert_equal "Cercle Conception", @group.name
    assert_equal "cercle-conception", @group.handle, "la poignée de mention suit le nom"
    assert_equal 2, @group.users.count, "renommer ne perd aucun membre"
  end

  test "un nom déjà pris dans le hub est refusé, lisiblement" do
    @hub.groups.create!(name: "Cercle Pépinière")
    patch hub_settings_group_path(@group), params: { group: { name: "Cercle Pépinière" } }
    assert_redirected_to hub_settings_groups_path
    assert_not_nil flash[:alert]
    assert_equal "Cercle Design", @group.reload.name
  end

  test "une @mention de groupe marche encore APRÈS renommage" do
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @admin)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin)
    message = Recording.compose!(bucket: project, creator: @admin, parent: board.root_recording,
                                 recordable: Message.new, title: "Sujet")
    @group.users << @member
    project.project_memberships.find_or_create_by!(user: @member)

    patch hub_settings_group_path(@group), params: { group: { name: "Équipe Verte" } }

    assert_difference -> { Notification.where(recipient: @member, kind: "mention").count }, 1 do
      post message_comments_path(message), params: { comment: { body: "Coucou @équipe-verte, à lire !" } }
    end
  end

  # ── Ce qui marchait continue de marcher ───────────────────────────────────

  test "retirer une personne et supprimer un groupe fonctionnent toujours" do
    @group.users << @member
    assert_difference -> { @group.users.count }, -1 do
      delete remove_member_hub_settings_group_path(@group, user_id: @member.id)
    end

    assert_difference -> { @hub.groups.count }, -1 do
      delete hub_settings_group_path(@group)
    end
  end

  test "créer un groupe depuis le nouvel écran" do
    assert_difference -> { @hub.groups.count }, 1 do
      post hub_settings_groups_path, params: { group: { name: "Cercle Pépinière" } }
    end
    assert_redirected_to hub_settings_groups_path
  end
end
