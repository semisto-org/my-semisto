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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @admin = User.create!(email_address: "admin-hub@exemple.org", password: "password", first_name: "Alix", last_name: "Admin")
    Membership.create!(user: @admin, hub: @hub, role: "admin")
    @candidate = User.create!(email_address: "camille@exemple.org", password: "password", first_name: "Camille", last_name: "Candidate")
    Membership.create!(user: @candidate, hub: @hub, role: "member")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @autre).update!(role: "admin")
      p.project_memberships.find_or_create_by!(user: @moi).update!(role: "member")
      p
    end
    sign_in_as @moi
  end

  def lire(p = @projet)
    get "/api/v1/my/projects/#{p.id}/people"
    JSON.parse(response.body)["project_people"]
  end

  def ecrire(verbe, chemin, params = {})
    send(verbe, "/api/v1#{chemin}", params: params, headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json)
  end

  def admin_du_hub! = memberships(:one_wallonie).update_column(:role, "admin")

  test "la liste : rôle dans le projet, créateur, moi ; ni Nova ni personne d'ailleurs" do
    r = lire
    assert_response :success
    noms = r["membres"].map { _1["id"] }
    assert_includes noms, @autre.id
    assert_includes noms, @moi.id
    autre = r["membres"].find { _1["id"] == @autre.id }
    assert_equal "admin", autre["role"]
    assert autre["createur"]
    moi = r["membres"].find { _1["id"] == @moi.id }
    assert_equal "member", moi["role"]
    assert moi["moi"]
    assert(r["membres"].none? { User.find(_1["id"]).kind == "ai" })
  end

  test "un membre qui écrit le projet ajoute une personne du hub ; il ne retire que lui-même" do
    r = lire
    assert r["peut_ajouter"]
    assert_not r["admin_du_hub"]
    assert_includes r["candidats"].map { _1["id"] }, @candidate.id
    assert_not_includes r["candidats"].map { _1["id"] }, @moi.id
    assert_includes r["admins_du_hub"].map { _1["name"] }, "Alix Admin"
    assert_equal "not_allowed", r["membres"].find { _1["id"] == @autre.id }["retrait"]
    assert_nil r["membres"].find { _1["id"] == @moi.id }["retrait"]

    ecrire(:post, "/projects/#{@projet.id}/people", user_id: @candidate.id)
    assert_response :created
    assert @projet.reload.members.include?(@candidate)

    ecrire(:delete, "/projects/#{@projet.id}/people/#{@candidate.id}")
    assert_response :forbidden

    ecrire(:post, "/projects/#{@projet.id}/invitations", emails: [ "nouvelle@exemple.org" ])
    assert_response :forbidden

    ecrire(:patch, "/my/hub/reglages/projets/#{@projet.id}/members/#{@candidate.id}/role", role: "admin")
    assert_response :forbidden
  end

  test "qui lit un projet sur invitation sans en être ne peut rien ajouter" do
    ferme = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.find_or_create_by!(user: @autre)
      p
    end
    r = lire(ferme)
    assert_response :success
    assert_not r["peut_ajouter"]
    assert_empty r["candidats"]
    ecrire(:post, "/projects/#{ferme.id}/people", user_id: @moi.id)
    assert_response :not_found
    assert_not ferme.reload.members.include?(@moi)
  end

  test "l'admin du hub invite par e-mail, change un rôle, retire quelqu'un" do
    admin_du_hub!
    r = lire
    assert r["admin_du_hub"]
    assert_empty r["admins_du_hub"]
    assert_nil r["membres"].find { _1["id"] == @moi.id }["retrait"]

    ecrire(:post, "/projects/#{@projet.id}/invitations", user_ids: [ @candidate.id ], emails: [ "nouvelle@exemple.org" ])
    assert_response :created
    assert_equal 2, JSON.parse(response.body)["added"].size

    ecrire(:patch, "/my/hub/reglages/projets/#{@projet.id}/members/#{@candidate.id}/role", role: "admin")
    assert_response :success
    assert_equal "admin", lire["membres"].find { _1["id"] == @candidate.id }["role"]

    ecrire(:delete, "/projects/#{@projet.id}/people/#{@candidate.id}")
    assert_response :no_content
    assert_not @projet.reload.members.include?(@candidate)
  end

  test "le dernier admin humain du projet ne part pas, et l'écran le dit d'avance" do
    @projet.project_memberships.find_by(user: @moi).update!(role: "admin")
    @projet.project_memberships.find_by(user: @autre).update!(role: "member")
    assert_equal "last_project_admin", lire["membres"].find { _1["id"] == @moi.id }["retrait"]
    ecrire(:delete, "/projects/#{@projet.id}/people/#{@moi.id}")
    assert_response :unprocessable_content
    assert_equal "last_project_admin", JSON.parse(response.body).dig("error", "code")
  end

  # v1 (projects/people#show) : le·la propriétaire n'est jamais proposé·e au
  # retrait par un autre, même par un admin du hub ; il·elle peut partir de soi.
  test "le propriétaire : jamais proposé au retrait par un autre, libre de partir lui-même" do
    admin_du_hub!
    @projet.project_memberships.find_by(user: @moi).update!(role: "admin")
    assert_equal "owner", lire["membres"].find { _1["id"] == @autre.id }["retrait"]

    sign_in_as @autre
    proprietaire = lire["membres"].find { _1["id"] == @autre.id }
    assert proprietaire["createur"]
    assert_nil proprietaire["retrait"], "il·elle se retire soi-même, comme en v1"
  end

  test "l'admin du hub est dit à part du rôle dans le projet" do
    r = lire
    admin = r["membres"].find { _1["id"] == @moi.id }
    assert_equal [ "member", false ], [ admin["role"], admin["admin_hub"] ]
    admin_du_hub!
    moi = lire["membres"].find { _1["id"] == @moi.id }
    assert_equal [ "member", true ], [ moi["role"], moi["admin_hub"] ]
  end

  test "mes notifications pour ce projet : lues, puis coupées par le geste de l'API" do
    assert_equal true, lire["mes_notifications"]
    ecrire(:patch, "/projects/#{@projet.id}/notifications", notify: false)
    assert_response :success
    assert_equal false, lire["mes_notifications"]
  end

  test "un accès porté par un groupe lié se nomme" do
    admin_du_hub!
    groupe = @hub.groups.create!(name: "Équipe verger")
    GroupMembership.create!(group: groupe, user: @candidate)
    ProjectGroup.create!(project: @projet, group: groupe)
    membre = lire["membres"].find { _1["id"] == @candidate.id }
    assert_equal [ "Équipe verger" ], membre["groupes"]
    assert_equal "carried_by_groups", membre["retrait"]
  end

  test "un projet d'un autre hub : 404 ; sans session : 401" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @autre)
    memberships(:one_catalunya).delete
    lire(ailleurs)
    assert_response :not_found
    sign_out
    lire
    assert_response :unauthorized
  end
end
