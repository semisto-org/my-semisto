require "test_helper"

# v2, « Les personnes du projet » (GET /api/v1/my/projects/:id/people) et les
# gestes que l'écran envoie, avec les règles de la v1 et de #122 :
# - la liste : les humains du projet, leur rôle dans le projet, le créateur,
#   les groupes qui les portent, et pourquoi un retrait n'est pas possible ;
# - ajouter une personne du hub : qui écrit le projet ; jamais un lecteur ;
# - inviter par e-mail, changer un rôle, retirer quelqu'un d'autre : admin du
#   hub ; se retirer soi-même : tout membre, sauf le dernier admin du projet ;
# - à qui demander quand je ne suis pas admin du hub ;
# - un projet d'un autre hub, 404.
class ApiMyProjectPeopleTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @admin = User.create!(email_address: "admin-hub@exemple.org", password: "password", first_name: "Alix", last_name: "Admin")
    Membership.create!(user: @admin, hub: @hub, role: "admin")
    @candidate = User.create!(email_address: "camille@exemple.org", password: "password", first_name: "Camille", last_name: "Candidate")
    Membership.create!(user: @candidate, hub: @hub, role: "member")
    @project = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @other_one).update!(role: "admin")
      p.project_memberships.find_or_create_by!(user: @me).update!(role: "member")
      p
    end
    sign_in_as @me
  end

  def read(p = @project)
    get "/api/v1/my/projects/#{p.id}/people"
    JSON.parse(response.body)["project_people"]
  end

  def write(verb, path, params = {})
    send(verb, "/api/v1#{path}", params: params, headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json)
  end

  def hub_admin! = memberships(:one_wallonie).update_column(:role, "admin")

  test "la liste : rôle dans le projet, créateur, moi ; ni Nova ni personne d'ailleurs" do
    r = read
    assert_response :success
    names = r["members"].map { _1["id"] }
    assert_includes names, @other_one.id
    assert_includes names, @me.id
    other = r["members"].find { _1["id"] == @other_one.id }
    assert_equal "admin", other["role"]
    assert other["creator"]
    me = r["members"].find { _1["id"] == @me.id }
    assert_equal "member", me["role"]
    assert me["me"]
    assert(r["members"].none? { User.find(_1["id"]).kind == "ai" })
  end

  test "un membre qui écrit le projet ajoute une personne du hub ; il ne retire que lui-même" do
    r = read
    assert r["can_add"]
    assert_not r["hub_admin"]
    assert_includes r["candidates"].map { _1["id"] }, @candidate.id
    assert_not_includes r["candidates"].map { _1["id"] }, @me.id
    assert_includes r["hub_admins"].map { _1["name"] }, "Alix Admin"
    assert_equal "not_allowed", r["members"].find { _1["id"] == @other_one.id }["removal"]
    assert_nil r["members"].find { _1["id"] == @me.id }["removal"]

    write(:post, "/projects/#{@project.id}/people", user_id: @candidate.id)
    assert_response :created
    assert @project.reload.members.include?(@candidate)

    write(:delete, "/projects/#{@project.id}/people/#{@candidate.id}")
    assert_response :forbidden

    write(:post, "/projects/#{@project.id}/invitations", emails: [ "nouvelle@exemple.org" ])
    assert_response :forbidden

    write(:patch, "/my/hub/settings/projects/#{@project.id}/members/#{@candidate.id}/role", role: "admin")
    assert_response :forbidden
  end

  test "qui lit un projet sur invitation sans en être ne peut rien ajouter" do
    closed = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @other_one)
      p
    end
    r = read(closed)
    assert_response :success
    assert_not r["can_add"]
    assert_empty r["candidates"]
    write(:post, "/projects/#{closed.id}/people", user_id: @me.id)
    assert_response :not_found
    assert_not closed.reload.members.include?(@me)
  end

  test "l'admin du hub invite par e-mail, change un rôle, retire quelqu'un" do
    hub_admin!
    r = read
    assert r["hub_admin"]
    assert_empty r["hub_admins"]
    assert_nil r["members"].find { _1["id"] == @me.id }["removal"]

    write(:post, "/projects/#{@project.id}/invitations", user_ids: [ @candidate.id ], emails: [ "nouvelle@exemple.org" ])
    assert_response :created
    assert_equal 2, JSON.parse(response.body)["added"].size

    write(:patch, "/my/hub/settings/projects/#{@project.id}/members/#{@candidate.id}/role", role: "admin")
    assert_response :success
    assert_equal "admin", read["members"].find { _1["id"] == @candidate.id }["role"]

    write(:delete, "/projects/#{@project.id}/people/#{@candidate.id}")
    assert_response :no_content
    assert_not @project.reload.members.include?(@candidate)
  end

  test "le dernier admin humain du projet ne part pas, et l'écran le dit d'avance" do
    @project.project_memberships.find_by(user: @me).update!(role: "admin")
    @project.project_memberships.find_by(user: @other_one).update!(role: "member")
    assert_equal "last_project_admin", read["members"].find { _1["id"] == @me.id }["removal"]
    write(:delete, "/projects/#{@project.id}/people/#{@me.id}")
    assert_response :unprocessable_content
    assert_equal "last_project_admin", JSON.parse(response.body).dig("error", "code")
  end

  # v1 (projects/people#show) : le·la propriétaire n'est jamais proposé·e au
  # retrait par un autre, même par un admin du hub ; il·elle peut partir de soi.
  test "le propriétaire : jamais proposé au retrait par un autre, libre de partir lui-même" do
    hub_admin!
    @project.project_memberships.find_by(user: @me).update!(role: "admin")
    assert_equal "owner", read["members"].find { _1["id"] == @other_one.id }["removal"]

    sign_in_as @other_one
    owner = read["members"].find { _1["id"] == @other_one.id }
    assert owner["creator"]
    assert_nil owner["removal"], "il·elle se retire soi-même, comme en v1"
  end

  test "l'admin du hub est dit à part du rôle dans le projet" do
    r = read
    admin = r["members"].find { _1["id"] == @me.id }
    assert_equal [ "member", false ], [ admin["role"], admin["admin_hub"] ]
    hub_admin!
    me = read["members"].find { _1["id"] == @me.id }
    assert_equal [ "member", true ], [ me["role"], me["admin_hub"] ]
  end

  test "mes notifications pour ce projet : lues, puis coupées par le geste de l'API" do
    assert_equal true, read["my_notifications"]
    write(:patch, "/projects/#{@project.id}/notifications", notify: false)
    assert_response :success
    assert_equal false, read["my_notifications"]
  end

  test "un accès porté par un groupe lié se nomme" do
    hub_admin!
    group = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: group, user: @candidate)
    ProjectGroup.create!(project: @project, group: group)
    member = read["members"].find { _1["id"] == @candidate.id }
    assert_equal [ { "id" => group.id, "name" => "Équipe verger" } ], member["groups"]
    assert_equal "carried_by_groups", member["removal"]
  end

  test "l'adresse e-mail de chaque membre est donnée (donnée de la v1)" do
    r = read
    assert_equal @other_one.email_address, r["members"].find { _1["id"] == @other_one.id }["email"]
    assert_equal @me.email_address, r["members"].find { _1["id"] == @me.id }["email"]
  end

  test "sortir une personne d'un groupe : admin du hub seul ; le groupe porteur se lit puis la sortie se relit" do
    group = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: group, user: @candidate)
    ProjectGroup.link!(project: @project, group: group)

    write(:delete, "/hub_settings/groups/#{group.id}/members/#{@candidate.id}")
    assert_response :forbidden
    assert GroupMembership.exists?(group: group, user: @candidate)

    hub_admin!
    assert_equal [ group.id ], read["members"].find { _1["id"] == @candidate.id }["groups"].map { _1["id"] }
    write(:delete, "/hub_settings/groups/#{group.id}/members/#{@candidate.id}")
    assert_response :no_content
    assert_not GroupMembership.exists?(group: group, user: @candidate)
    assert_not_includes read["members"].map { _1["id"] }, @candidate.id
  end

  test "sortir du groupe la seule personne qui porte le projet : 422 member_protected, dite avec ses messages" do
    hub_admin!
    single = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Seul", kind: "circle", creator: @other_one, access: "invite_only")
      p
    end
    group = @hub.groups.create!(name: "Porteurs")
    GroupMembership.create!(group: group, user: @candidate)
    ProjectGroup.link!(project: single, group: group)
    single.project_memberships.where.not(user_id: @candidate.id).delete_all
    write(:delete, "/hub_settings/groups/#{group.id}/members/#{@candidate.id}")
    assert_response :unprocessable_content
    assert_equal "member_protected", JSON.parse(response.body).dig("error", "code")
    assert JSON.parse(response.body).dig("error", "messages").present?
  end

  test "les groupes du hub ne comptent ni n'aperçoivent une personne sortie du hub" do
    group = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: group, user: @candidate)
    exited = User.create!(email_address: "sorti@exemple.org", password: "password", first_name: "Sam", last_name: "Sorti")
    GroupMembership.create!(group: group, user: exited)
    g = read["hub_groups"].find { _1["name"] == "Équipe verger" }
    assert_equal 1, g["members"]
    assert_equal [ "Camille Candidate" ], g["preview"]
  end

  test "un projet d'un autre hub : 404 ; sans session : 401" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @other_one)
    memberships(:one_catalunya).delete
    read(elsewhere)
    assert_response :not_found
    sign_out
    read
    assert_response :unauthorized
  end

  # --- Groupes, sourdine, bascule d'accès (v1 projects/people#show) ---------

  test "la sourdine se lit par personne, jamais sur moi, et suit POST/DELETE /mutes" do
    assert_equal false, read["members"].find { _1["id"] == @other_one.id }["mute"]
    write(:post, "/mutes", muted_id: @other_one.id)
    assert_response :created
    r = read
    assert_equal true, r["members"].find { _1["id"] == @other_one.id }["mute"]
    assert_equal false, r["members"].find { _1["id"] == @me.id }["mute"]
    write(:delete, "/mutes/#{@other_one.id}")
    assert_equal false, read["members"].find { _1["id"] == @other_one.id }["mute"]
  end

  test "les groupes du hub : liés ou non, combien de personnes sont là par eux, rien d'un autre hub" do
    hub_admin!
    linked = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: linked, user: @candidate)
    free = @hub.groups.create!(name: "Cercle design")
    GroupMembership.create!(group: free, user: @admin)
    hubs(:catalunya).groups.create!(name: "Cercle étranger")
    ProjectGroup.link!(project: @project, group: linked)

    r = read
    assert_equal true, r["can_manage_groups"]
    names = r["hub_groups"].map { _1["name"] }
    assert_equal [ "Cercle design", "Équipe verger" ], names
    g = r["hub_groups"].find { _1["name"] == "Équipe verger" }
    assert_equal [ true, 1, 1, [ "Camille Candidate" ] ], [ g["linked"], g["members"], g["drifted_here"], g["preview"] ]
    assert_equal false, r["hub_groups"].find { _1["name"] == "Cercle design" }["linked"]
  end

  test "lier et délier un groupe par l'API : admin du hub seulement" do
    group = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: group, user: @candidate)
    assert_equal false, read["can_manage_groups"]
    write(:post, "/projects/#{@project.id}/groups", group_id: group.id)
    assert_response :forbidden
    hub_admin!
    write(:post, "/projects/#{@project.id}/groups", group_id: group.id)
    assert_response :created
    assert_includes @project.reload.member_ids, @candidate.id
    write(:delete, "/projects/#{@project.id}/groups/#{group.id}")
    assert_response :no_content
    assert_not_includes @project.reload.member_ids, @candidate.id
  end

  test "créer un groupe depuis l'écran : admin du hub seulement" do
    write(:post, "/hub_settings/groups", name: "Les semis")
    assert_response :forbidden
    hub_admin!
    assert_difference -> { @hub.groups.count }, 1 do
      write(:post, "/hub_settings/groups", name: "Les semis")
    end
    assert_response :created
  end

  test "la bascule d'accès : lue pour l'admin du hub seul, jamais pour le QG" do
    assert_equal false, read["can_change_access"]
    hub_admin!
    assert_equal true, read["can_change_access"]
    qg = @hub.ensure_hq!(@me)
    assert_equal false, read(qg)["can_change_access"]
  end

  test "PATCH people/access : l'admin du hub bascule dans les deux sens, la réponse porte l'état" do
    hub_admin!
    write(:patch, "/my/projects/#{@project.id}/people/access", access: "all_access")
    assert_response :success
    assert_equal "all_access", @project.reload.access
    assert_equal "all_access", JSON.parse(response.body)["project_people"]["project"]["access"]
    write(:patch, "/my/projects/#{@project.id}/people/access", access: "invite_only")
    assert_equal "invite_only", @project.reload.access
  end

  test "PATCH people/access : refusé à qui n'est pas admin du hub, même admin du projet" do
    @project.project_memberships.find_by(user: @me).update!(role: "admin")
    write(:patch, "/my/projects/#{@project.id}/people/access", access: "all_access")
    assert_response :forbidden
    assert_equal "invite_only", @project.reload.access
  end

  test "PATCH people/access : valeur inconnue 422, QG et Builder restent ouverts, autre hub 404" do
    hub_admin!
    write(:patch, "/my/projects/#{@project.id}/people/access", access: "secret")
    assert_response :unprocessable_content
    assert_equal "invalid_access", JSON.parse(response.body)["error"]["code"]
    qg = @hub.ensure_hq!(@me)
    write(:patch, "/my/projects/#{qg.id}/people/access", access: "invite_only")
    assert_response :unprocessable_content
    assert_equal "hq_access_fixed", JSON.parse(response.body)["error"]["code"]
    assert_equal "all_access", qg.reload.access
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @other_one)
    memberships(:one_catalunya).delete
    write(:patch, "/my/projects/#{elsewhere.id}/people/access", access: "all_access")
    assert_response :not_found
  end

  test "PATCH people/access est un geste de l'écran : un jeton Bearer est refusé" do
    hub_admin!
    token = ApiToken.create!(user: @me, hub: @hub, name: "admin")
    sign_out
    patch "/api/v1/my/projects/#{@project.id}/people/access", params: { access: "all_access" }, as: :json,
          headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body)["error"]["code"]
    assert_equal "invite_only", @project.reload.access
  end

  test "la v1 « Personnes » redirige vers l'écran React, et un projet fermé reste un 404" do
    post switch_hub_path(@hub)
    get "/projects/#{@project.id}/people"
    assert_redirected_to "/app/projects/#{@project.id}/people"
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @other_one)
    get "/projects/#{elsewhere.id}/people"
    assert_response :not_found
  end
end
