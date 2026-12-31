require "test_helper"

# v2 (C4) : l'onglet Accès de la fiche d'un contact (`/api/v1/my/contacts/:id/access`)
# et les gestes déjà dans l'API qu'il appelle (lentilles, rôle, départ du hub,
# lien de connexion). Admins du hub, personnes seulement, rien d'un autre hub.
class ApiMyContactAccessTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de Wallonie (le seul)
    @second_one = users(:two)   # membre de Wallonie
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "contacto") { |g| g.granted_by = @admin }
    sign_in_as @admin
    post switch_hub_path(@hub)
    # La fiche de users(:two), retrouvée par son e-mail (fixtures du compte).
    @bruno = @hub.contacts.create!(kind: "person", first_name: "Bruno", last_name: "Exemple", email: @second_one.email_address)
    @project = Project.create!(hub: @hub, name: "Verger Exemple", kind: "circle", creator: @admin, access: "invite_only")
  end

  def url(contact, rest = "") = "/api/v1/my/contacts/#{contact.id}/access#{rest}"

  def access(contact = @bruno)
    get url(contact)
    assert_response :success
    JSON.parse(response.body).fetch("contact_access")
  end

  def body = JSON.parse(response.body)

  test "la garde : admin du hub avec la lentille Contacts, sinon 403" do
    sign_in_as @second_one
    post switch_hub_path(@hub)
    get url(@bruno)
    assert_response :forbidden
    post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    assert_response :forbidden

    sign_in_as @admin
    post switch_hub_path(@hub)
    InterfaceGrant.where(user: @admin, hub: @hub, interface: "contacto").destroy_all
    get url(@bruno)
    assert_response :forbidden
  end

  test "un contact d'un autre hub est un 404 partout ; une organisation est refusée" do
    elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Carla", last_name: "Ailleurs", email: @second_one.email_address)
    get url(elsewhere)
    assert_response :not_found
    post url(elsewhere, "/hub"), headers: SAME_ORIGIN
    assert_response :not_found
    post url(elsewhere, "/projects"), params: { project_id: @project.id }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    delete url(elsewhere, "/projects/#{@project.id}"), headers: SAME_ORIGIN
    assert_response :not_found
    post url(elsewhere, "/impersonation"), headers: SAME_ORIGIN
    assert_response :not_found

    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    get url(org)
    assert_response :unprocessable_content
    assert_equal "person_only", body.dig("error", "code")
  end

  test "l'état : le compte retrouvé par e-mail, son adhésion d'ici, ses lentilles d'ici, ce qu'il voit" do
    InterfaceGrant.create!(user: @second_one, hub: @hub, interface: "academio", granted_by: @admin)
    InterfaceGrant.create!(user: @second_one, hub: hubs(:catalunya), interface: "financio", granted_by: @admin)
    a = access
    assert a["account"]
    assert_equal({ "id" => @hub.id, "name" => @hub.name, "active" => true, "membership_id" => memberships(:two_wallonie).id, "user_id" => @second_one.id,
                   "role" => "member", "projects_access" => "all", "only_admin" => false, "me" => false, "lenses" => [ "academio" ] }, a["hub"])
    assert_equal InterfaceGrant::MANAGEABLE_FROM_HUB, a["lenses"].map { |l| l["key"] }
    assert_includes a["addable_projects"].map { |p| p["name"] }, "Verger Exemple"
    assert a["impersonation"]["possible"] == false, "la v1 exige un membre RELIÉ, pas retrouvé par e-mail"
    assert_equal [ I18n.t("interface.academio") ], a["sees"]["lenses"], "rien du grant d'un autre hub"
    assert a["sees"]["application"]
    assert_not_includes response.body, hubs(:catalunya).name
  end

  test "activer : un compte existant rejoint le hub sans e-mail ; sans compte, il est créé et invité" do
    memberships(:two_wallonie).destroy!
    assert_not access["hub"]["active"]
    assert_no_enqueued_emails do
      post url(@bruno, "/hub"), headers: SAME_ORIGIN
    end
    assert_response :created
    assert body.dig("contact_access", "hub", "active")
    assert_equal "member", @hub.memberships.find_by(user: @second_one).role

    zoe = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org")
    assert_not access(zoe)["account"]
    assert_difference -> { User.count }, 1 do
      post url(zoe, "/hub"), headers: SAME_ORIGIN
    end
    assert body["invitee"]
    assert @hub.memberships.exists?(user: User.find_by(email_address: "zoe@exemple.org"))

    without = @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Adresse")
    post url(without, "/hub"), headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "email_required", body.dig("error", "code")
  end

  test "projets : un admin ajoute à un projet du hub dont il n'est pas membre, puis retire, sous les gardes" do
    @project.project_memberships.where(user: @admin).delete_all
    post url(@bruno, "/projects"), params: { project_id: @project.id }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    assert @project.project_memberships.exists?(user: @second_one)
    assert_equal [ "Verger Exemple" ], body.dig("contact_access", "projects").map { |p| p["name"] }

    # Seul humain du projet : on ne le retire pas.
    delete url(@bruno, "/projects/#{@project.id}"), headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "last_member", body.dig("error", "code")

    @project.project_memberships.find_or_create_by!(user: @admin)
    delete url(@bruno, "/projects/#{@project.id}"), headers: SAME_ORIGIN
    assert_response :success
    assert_not @project.project_memberships.exists?(user: @second_one)

    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Projet Ailleurs", kind: "circle", creator: @admin)
    post url(@bruno, "/projects"), params: { project_id: elsewhere.id }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "C0 : le niveau Projets et le rôle dans chaque projet, et « Ce que X voit » les suit" do
    @project.project_memberships.create!(user: @second_one, role: "member")
    Project.create!(hub: @hub, name: "Mare Exemple", kind: "circle", creator: @admin, access: "invite_only")
    a = access
    assert_equal [ [ "Verger Exemple", "member" ] ], a["projects"].map { |p| [ p["name"], p["role"] ] }
    wide = a["sees"]["readable_projects"]

    patch "/api/v1/my/hub/settings/people/#{a["hub"]["membership_id"]}/projects_access", params: { projects_access: "own" }, headers: SAME_ORIGIN
    assert_response :success
    a = access
    assert_equal "own", a["hub"]["projects_access"]
    assert_operator a["sees"]["readable_projects"], :<, wide, "« Ses projets » reads fewer projects"
    assert_equal Project.accessible_to(@second_one, @hub).where(is_template: false).count, a["sees"]["readable_projects"]
  end

  test "projets : pas pour quelqu'un qui n'est pas actif dans le hub" do
    memberships(:two_wallonie).destroy!
    post url(@bruno, "/projects"), params: { project_id: @project.id }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "not_in_hub", body.dig("error", "code")
  end

  test "les gestes repris des Réglages : lentilles en liste blanche, dernier admin gardé, lien de connexion" do
    membership = access["hub"]["membership_id"]
    post "/api/v1/my/hub/settings/people/#{membership}/lenses", params: { lens: "contacto" }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    post "/api/v1/my/hub/settings/people/#{membership}/lenses", params: { lens: "nurserio" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal [ "contacto" ], access["hub"]["lenses"]

    me = @hub.contacts.create!(kind: "person", first_name: "Admin", last_name: "Exemple", email: @admin.email_address)
    a = access(me)
    assert a["hub"]["only_admin"]
    assert a["hub"]["me"]
    patch "/api/v1/hub_settings/people/#{a["hub"]["membership_id"]}/role", params: { role: "member" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "admin", @hub.memberships.find_by(user: @admin).role

    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @second_one, { from_admin: true } ] do
      post "/api/v1/my/hub/settings/people/#{membership}/login-link", headers: SAME_ORIGIN
    end
  end

  test "ouvrir My Semisto au nom de : un jeton de 5 minutes, un Event, depuis l'écran seulement" do
    @bruno.update!(member: members(:two_member))
    assert access["impersonation"]["possible"]

    token = ApiToken.create!(user: @admin, hub: @hub, name: "script", scopes: %w[contacto])
    post url(@bruno, "/impersonation"), headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")

    assert_difference -> { Event.where(action: "my_semisto.impersonated").count }, 1 do
      post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    end
    assert_response :created
    render_token = Rack::Utils.parse_query(URI(body["url"]).query)["token"]
    assert_equal members(:two_member), MySemisto::Token.verify(render_token)
    assert_equal 300, body["expires_in"]
    travel 6.minutes do
      assert_nil MySemisto::Token.verify(render_token)
    end

    without = @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Membre", email: "sans@exemple.org")
    post url(without, "/impersonation"), headers: SAME_ORIGIN
    assert_response :unprocessable_content
  end

  # 2026-12-22 (Cathy Brizion) : une seule app qui s'adapte au rôle. Pour une
  # personne ACTIVE du hub, ouvrir « en son nom » son espace membre montrait un
  # menu amputé : un superadmin y entre donc par la prise d'identité d'équipe.
  test "une personne active du hub, pour un superadmin : la prise d'identité d'équipe, journalisée" do
    @admin.update!(superadmin: true)
    @bruno.update!(member: members(:two_member))
    assert_equal({ "possible" => true, "mode" => "team", "partielle" => false }, access["impersonation"])

    assert_difference -> { ImpersonationSession.count } => 1, -> { Event.where(action: "my_semisto.impersonated").count } => 1 do
      post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    end
    assert_response :created
    assert_equal "team", body["mode"]
    assert_equal "/app", body["redirect"]
    imp = ImpersonationSession.last
    assert_equal [ @admin, @second_one, @hub ], [ imp.superadmin, imp.target_user, imp.hub ]

    # La session de CE navigateur est désormais celle de Bruno : /me le dit.
    get "/api/v1/me"
    assert_equal @second_one.id, body.dig("me", "id")
    assert body.dig("me", "active_member")
  end

  test "une personne active du hub, pour un admin non superadmin : son espace membre, signalé comme partiel" do
    @bruno.update!(member: members(:two_member))
    assert_equal({ "possible" => true, "mode" => "member", "partielle" => true }, access["impersonation"])
    assert_no_difference -> { ImpersonationSession.count } do
      post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    end
    assert_response :created
    assert_equal "member", body["mode"]
    assert body["url"].present?
  end

  test "la prise d'identité d'équipe : jamais soi-même, jamais d'empilement" do
    @admin.update!(superadmin: true)
    me = @hub.contacts.create!(kind: "person", first_name: "Moi", last_name: "Admin", email: @admin.email_address)
    assert_equal "member", access(me)["impersonation"]["mode"], "pas soi-même (ImpersonationSession.refus)"

    post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    assert_response :created
    # Bruno n'est pas admin : la porte de l'onglet se ferme d'elle-même pendant la prise.
    post url(@bruno, "/impersonation"), headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal 1, ImpersonationSession.count
  end
end
