require "test_helper"

# #1021 (ISC-863) — LIER ET DÉLIER PAR L'API PRIVÉE.
#
# Mandat API-first : tout geste de l'app existe à l'API. Et surtout, la preuve
# que la règle n'habite pas une vue — changer l'appartenance AILLEURS QU'À
# L'ÉCRAN produit exactement les mêmes accès, parce que la réconciliation vit
# dans `ProjectGroup` et `GroupMembership`.
class ApiProjectGroupsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one) # admin du hub Wallonie
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @admin, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle",
                              access: "invite_only", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    @group = @hub.groups.create!(name: "Cercle Design")
    @groupie = users(:two)
    @group.group_memberships.create!(user: @groupie)
  end

  test "index dit, pour chaque groupe du hub, s'il est lié et combien de personnes sont là par lui" do
    get "/api/v1/projects/#{@project.id}/groups", headers: @auth
    assert_response :success
    card = JSON.parse(response.body)["groups"].find { |g| g["id"] == @group.id }
    assert_equal false, card["linked"]
    assert_equal 1, card["members"]
    assert_equal 0, card["derived_here"]

    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    get "/api/v1/projects/#{@project.id}/groups", headers: @auth
    card = JSON.parse(response.body)["groups"].find { |g| g["id"] == @group.id }
    assert_equal true, card["linked"]
    assert_equal 1, card["derived_here"]
  end

  test "lier par l'API fait entrer les personnes du groupe, en dérivé, et reste idempotent" do
    assert_difference -> { @project.project_memberships.count }, 1 do
      post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    end
    assert_response :created
    assert_not @project.project_memberships.find_by(user: @groupie).direct

    assert_no_difference -> { ProjectGroup.count } do
      post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    end
    assert_response :created
  end

  test "délier par l'API retire les accès dérivés" do
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    assert_difference -> { @project.project_memberships.count }, -1 do
      delete "/api/v1/projects/#{@project.id}/groups/#{@group.id}", headers: @auth
    end
    assert_response :no_content
    assert_not @project.reload.members.include?(@groupie)
  end

  test "délier par l'API est refusé s'il vide le projet, sous un code nommé" do
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    @project.project_memberships.where(user: @admin).destroy_all

    delete "/api/v1/projects/#{@project.id}/groups/#{@group.id}", headers: @auth
    assert_response :unprocessable_content
    assert_equal "last_human_member", JSON.parse(response.body).dig("error", "code")
  end

  test "un groupe d'un autre hub, ou non lié, ne se manipule pas" do
    foreign = hubs(:catalunya).groups.create!(name: "Cercle Barcelone")
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: foreign.id }, headers: @auth
    assert_response :not_found

    delete "/api/v1/projects/#{@project.id}/groups/#{@group.id}", headers: @auth
    assert_response :not_found
    assert_equal "group_not_linked", JSON.parse(response.body).dig("error", "code")
  end

  test "un non-admin du hub ne lie ni ne délie" do
    member = users(:two)
    @project.project_memberships.create!(user: member)
    token = ApiToken.create!(user: member, hub: @hub, name: "cli-membre")
    headers = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: headers
    assert_response :forbidden
    assert_equal 0, ProjectGroup.count
  end

  # --- LA preuve : la règle n'est pas dans une vue --------------------------

  test "retirer quelqu'un du groupe HORS de l'écran retire bien ses accès dérivés" do
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    assert_includes @project.reload.members, @groupie

    # Aucun contrôleur : la porte de l'import et de la console. La gestion des
    # membres d'un groupe reste aux Paramètres du hub (hors périmètre #1021) —
    # ce qui se prouve ici, c'est que la réconciliation ne dépend d'AUCUNE porte.
    GroupMembership.find_by(group: @group, user: @groupie).destroy!

    assert_not @project.reload.members.include?(@groupie)
    get "/api/v1/projects/#{@project.id}/people", headers: @auth
    assert_not(JSON.parse(response.body)["people"].any? { |p| p["id"] == @groupie.id })
  end

  test "entrer dans le groupe hors de l'écran ouvre les projets liés" do
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth
    new = User.create!(email_address: "nouvelle-api@example.com", full_name: "Nouvelle", password: "secret123")
    @hub.memberships.create!(user: new, role: "member")

    @group.group_memberships.create!(user: new)

    get "/api/v1/projects/#{@project.id}/people", headers: @auth
    assert(JSON.parse(response.body)["people"].any? { |p| p["id"] == new.id })
  end

  test "l'API refuse le retrait individuel d'une personne portée par un groupe lié" do
    post "/api/v1/projects/#{@project.id}/groups", params: { group_id: @group.id }, headers: @auth

    delete "/api/v1/projects/#{@project.id}/people/#{@groupie.id}", headers: @auth
    assert_response :unprocessable_content
    assert_equal "carried_by_groups", JSON.parse(response.body).dig("error", "code")
    assert_includes @project.reload.members, @groupie
  end
end
