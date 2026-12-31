require "test_helper"

# v2 (C5) : les Réglages du hub en React, Personnes et Groupes
# (`/api/v1/my/hub/settings/…`). Garde admin partout, isolation par les
# adhésions du hub, et les gestes qui manquaient à l'API (lentilles, avatar,
# lien de connexion) passent par les mêmes méthodes que la v1.
class ApiMyHubAdminSettingsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  BASE = "/api/v1/my/hub/settings".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @membership = memberships(:two_wallonie)
  end

  def corps = JSON.parse(response.body)

  def signed_image(par: @admin, hub: @hub, type: "image/png")
    png = "\x89PNG\r\n\x1A\n".b + ("\x00" * 64)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: "avatar.png", content_type: type,
                                           metadata: { "api_upload" => { "user_id" => par.id, "hub_id" => hub.id } }).signed_id
  end

  test "un membre non admin : 403 partout, rien n'est écrit" do
    sign_in_as @member
    post switch_hub_path(@hub)
    get "#{BASE}/people"
    assert_response :forbidden
    get "#{BASE}/groups"
    assert_response :forbidden
    assert_no_difference -> { InterfaceGrant.count } do
      post "#{BASE}/people/#{memberships(:one_wallonie).id}/lenses", params: { lentille: "administratio" }, headers: SAME_ORIGIN
    end
    assert_response :forbidden
  end

  test "Personnes : la navigation, les personnes du hub seulement, leurs lentilles gouvernées d'ici" do
    InterfaceGrant.create!(user: @member, interface: "contacto", hub: @hub, granted_by: @admin)
    InterfaceGrant.create!(user: @member, interface: "academio", hub: @other_hub, granted_by: @admin)
    foreign = User.create!(email_address: "eve@exemple.org", first_name: "Ève", last_name: "Dupont", password: "secret-secret-1")
    @other_hub.memberships.create!(user: foreign, role: "member")

    get "#{BASE}/people"
    assert_response :success
    p = corps["hub_reglages_personnes"]
    assert_equal @hub.name, p["hub"]["nom"]
    entries = p["navigation"].flat_map { |g| g["entrees"] }
    assert_equal "/app/hub/settings/people", entries.find { |e| e["cle"] == "personnes" }["url"]
    assert_equal "/app/hub/settings/groups", entries.find { |e| e["cle"] == "groupes" }["url"]
    assert_equal "/app/hub/settings", entries.find { |e| e["cle"] == "general" }["url"]

    ids = p["personnes"].map { |x| x["user_id"] }
    assert_includes ids, @member.id
    assert_not_includes ids, foreign.id
    row = p["personnes"].find { |x| x["user_id"] == @member.id }
    assert_equal @membership.id, row["membership_id"]
    assert_equal [ "contacto" ], row["lentilles"], "le grant d'un autre hub ne se lit pas ici"
    assert_equal "member", row["role"]
    assert_equal false, row["moi"]
    assert_nil row["avatar_url"]
    me = p["personnes"].find { |x| x["user_id"] == @admin.id }
    assert me["moi"]
    assert me["seul_admin"]
    assert_equal %w[financio administratio contacto conceptio academio mail], p["lentilles"].map { |l| l["cle"] }
    assert p["projets"].all? { |pr| @hub.projects.active.where(is_template: false).exists?(pr["id"]) }
  end

  # Règles portées de l'écran v1 « Personnes et rôles » (qui redirige maintenant vers l'écran React) :
  # chaque ligne de ce que la v1 montrait par personne vient de cette réponse.
  test "Personnes : le nom complet, l'e-mail de connexion et la présence « Vu en ligne » (jamais le prénom seul)" do
    @member.update!(first_name: "Marie-Claire", last_name: "Van den Berg")
    @admin.update_column(:last_seen_at, 3.days.ago)
    @member.update_column(:last_seen_at, nil)

    get "#{BASE}/people"
    rows = corps["hub_reglages_personnes"]["personnes"].index_by { |x| x["user_id"] }
    assert_equal "Marie-Claire Van den Berg", rows[@member.id]["nom"]
    assert_equal @member.email_address, rows[@member.id]["email"], "l'e-mail DE CONNEXION, pas celui d'un contact"
    assert_equal "Vu en ligne : jamais", rows[@member.id]["vu"]
    assert_match(/\AVu en ligne : il y a /, rows[@admin.id]["vu"])
  end

  test "Personnes : les accès offerts sont ceux que le hub gouverne, nommés en français, sans In Situ, Nurserio, Planto ni Builder" do
    get "#{BASE}/people"
    lenses = corps["hub_reglages_personnes"]["lentilles"]
    assert_equal({ "financio" => "Finances", "administratio" => "Administratif", "contacto" => "Contacts",
                   "conceptio" => "Design Labs Dashboard", "academio" => "Academy", "mail" => "Mail" },
                 lenses.to_h { |l| [ l["cle"], l["libelle"] ] })
    assert_empty(%w[in_situ nurserio planto builder] & lenses.map { |l| l["cle"] })
    assert_no_match(/Administratio\b|Contacto\b|\bPlanto\b|Conceptio\b|Academio\b/, lenses.map { |l| l["libelle"] }.join(" "))
  end

  test "Personnes : « dans quels projets ? » offre les projets actifs du hub, ni modèle, ni archivé, ni d'un autre hub" do
    active = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)
    template = Project.create!(hub: @hub, name: "Gabarit", kind: "circle", creator: @admin, is_template: true)
    archive = Project.create!(hub: @hub, name: "Vieux chantier", kind: "circle", creator: @admin)
    archive.archive!
    elsewhere = Project.create!(hub: @other_hub, name: "Chantier catalan", kind: "circle", creator: @admin)

    get "#{BASE}/people"
    ids = corps["hub_reglages_personnes"]["projets"].map { |pr| pr["id"] }
    assert_includes ids, active.id
    assert_not_includes ids, template.id
    assert_not_includes ids, archive.id
    assert_not_includes ids, elsewhere.id
  end

  test "Personnes : chaque projet de l'étape porte la couleur de son pôle (la pastille de la v1), prune sans pôle" do
    pole = @hub.poles.find_by(canonical_key: "academy") || @hub.poles.create!(label: "Academy", canonical_key: "academy")
    with_pole = Project.create!(hub: @hub, name: "Cursus 2027", kind: "circle", creator: @admin, pole: pole)
    without_pole = Project.create!(hub: @hub, name: "Sans pôle", kind: "circle", creator: @admin)

    get "#{BASE}/people"
    rows = corps["hub_reglages_personnes"]["projets"].index_by { |pr| pr["id"] }
    assert_equal DashboardHelper::POLE_HEX["academy"], rows[with_pole.id]["couleur"]
    assert_equal "#5b5781", rows[without_pole.id]["couleur"]
  end

  test "Personnes : un avatar dont le fichier manque sur le disque ne fait pas échouer la liste (la pastille d'initiales prend le relais)" do
    @member.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    blob = @member.avatar.blob
    blob.service.delete(blob.key) # orphelin : blob en base, fichier absent du disque

    get "#{BASE}/people"
    assert_response :success
    row = corps["hub_reglages_personnes"]["personnes"].find { |x| x["user_id"] == @member.id }
    assert row["avatar_url"].present?, "l'adresse de l'image est donnée ; c'est l'écran qui retombe sur les initiales si elle échoue"
  end

  test "Personnes : la période calme est dite à l'écran avant d'inviter, et se lève après" do
    travel_to Date.new(2026, 8, 25) do
      sign_in_as @admin
      post switch_hub_path(@hub)
      get "#{BASE}/people"
      assert_equal true, corps["hub_reglages_personnes"]["periode_calme"]
    end
    travel_to Date.new(2026, 9, 5) do
      sign_in_as @admin
      post switch_hub_path(@hub)
      get "#{BASE}/people"
      assert_equal false, corps["hub_reglages_personnes"]["periode_calme"]
    end
  end

  test "accorder puis retirer une lentille : même grant tracé, deux Event" do
    assert_difference -> { InterfaceGrant.count } => 1, -> { Event.where(action: "interface_grant_granted").count } => 1 do
      post "#{BASE}/people/#{@membership.id}/lenses", params: { lentille: "administratio" }, headers: SAME_ORIGIN
    end
    assert_response :created
    assert_equal [ "administratio" ], corps["personne"]["lentilles"]
    grant = InterfaceGrant.last
    assert_equal [ @hub.id, @admin.id ], [ grant.hub_id, grant.granted_by_id ]

    post "#{BASE}/people/#{@membership.id}/lenses", params: { lentille: "administratio" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "already_granted", corps["error"]["code"]

    assert_difference -> { InterfaceGrant.count } => -1, -> { Event.where(action: "interface_grant_revoked").count } => 1 do
      delete "#{BASE}/people/#{@membership.id}/lenses/administratio", headers: SAME_ORIGIN
    end
    assert_response :success
    assert_equal [], corps["personne"]["lentilles"]

    delete "#{BASE}/people/#{@membership.id}/lenses/administratio", headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "une lentille gelée ou inconnue ne s'attribue pas d'ici" do
    %w[planto builder nurserio projecto inexistante].each do |key|
      assert_no_difference -> { InterfaceGrant.count } do
        post "#{BASE}/people/#{@membership.id}/lenses", params: { lentille: key }, headers: SAME_ORIGIN
      end
      assert_response :unprocessable_content
      assert_equal "unknown_lens", corps["error"]["code"]
    end
  end

  test "une adhésion d'un autre hub : 404, rien n'est écrit" do
    foreign = memberships(:one_catalunya)
    assert_no_difference -> { InterfaceGrant.count } do
      post "#{BASE}/people/#{foreign.id}/lenses", params: { lentille: "administratio" }, headers: SAME_ORIGIN
    end
    assert_response :not_found
    put "#{BASE}/people/#{foreign.id}/avatar", params: { avatar: signed_image }, headers: SAME_ORIGIN
    assert_response :not_found
    assert_no_enqueued_emails do
      post "#{BASE}/people/#{foreign.id}/login-link", headers: SAME_ORIGIN
    end
    assert_response :not_found
  end

  test "un grant hub-scopé d'un AUTRE hub ne se retire pas d'ici" do
    InterfaceGrant.create!(user: @member, interface: "contacto", hub: @other_hub, granted_by: @admin)
    assert_no_difference -> { InterfaceGrant.count } do
      delete "#{BASE}/people/#{@membership.id}/lenses/contacto", headers: SAME_ORIGIN
    end
    assert_response :not_found
  end

  test "l'avatar : posé depuis un envoi direct à moi pour ce hub, borné aux images" do
    put "#{BASE}/people/#{@membership.id}/avatar", params: { avatar: signed_image }, headers: SAME_ORIGIN
    assert_response :success
    assert @member.reload.avatar.attached?
    assert corps["personne"]["avatar_url"].present?

    # Le blob d'un autre (ou réservé pour un autre hub) ne s'attache pas.
    put "#{BASE}/people/#{@membership.id}/avatar", params: { avatar: signed_image(par: @member) }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps["error"]["code"]
    put "#{BASE}/people/#{@membership.id}/avatar", params: { avatar: signed_image(hub: @other_hub) }, headers: SAME_ORIGIN
    assert_equal "invalid_signed_id", corps["error"]["code"]

    # Un PDF n'est pas un avatar, l'ancien reste.
    pdf = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4"), filename: "x.pdf", content_type: "application/pdf",
                                                 metadata: { "api_upload" => { "user_id" => @admin.id, "hub_id" => @hub.id } }).signed_id
    put "#{BASE}/people/#{@membership.id}/avatar", params: { avatar: pdf }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_avatar", corps["error"]["code"]
    assert_equal "image/png", @member.reload.avatar.content_type
  end

  test "le lien de connexion : depuis l'écran, le même e-mail que la v1" do
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @member, { from_admin: true } ] do
      post "#{BASE}/people/#{@membership.id}/login-link", headers: SAME_ORIGIN
    end
    assert_response :accepted
    assert_equal @member.full_name, corps["envoye_a"]
  end

  test "le lien de connexion est refusé à un jeton Bearer (porte d'authentification)" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    assert_no_enqueued_emails do
      post "#{BASE}/people/#{@membership.id}/login-link", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    end
    assert_response :forbidden
    assert_equal "screen_only", corps["error"]["code"]
  end

  test "Groupes : les groupes du hub, leurs membres et les personnes du hub" do
    group = @hub.groups.create!(name: "Équipe design")
    group.add_members!([ @member.id ])
    @other_hub.groups.create!(name: "Ailleurs")

    get "#{BASE}/groups"
    assert_response :success
    g = corps["hub_reglages_groupes"]
    assert_equal [ "Équipe design" ], g["groupes"].map { |x| x["nom"] }
    assert_equal [ @member.id ], g["groupes"].first["membres"].map { |m| m["user_id"] }
    assert_equal @hub.memberships.count, g["personnes"].size
  end

  # La garde manquante de la v1 : « Membre » dans le menu de rôle laissait le
  # hub sans admin.
  test "le dernier admin ne redevient pas membre (API et écran v1)" do
    single = memberships(:one_wallonie)
    patch "/api/v1/hub_settings/people/#{single.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "last_admin", corps["error"]["code"]
    assert single.reload.admin?

    patch "/hub_settings/people/#{single.id}/role", params: { role: "member" }
    assert_redirected_to "/hub_settings/people"
    assert single.reload.admin?

    # Avec un second admin, le premier peut redevenir membre.
    @membership.update!(role: "admin")
    patch "/api/v1/hub_settings/people/#{single.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "member", single.reload.role
  end

  test "le dernier admin ne redevient pas membre par l'écran Personnes d'un projet (v1 et API)" do
    single = memberships(:one_wallonie)
    project = @hub.projects.create!(name: "Verger partagé", kind: "circle", creator: @admin, status: "active")
    project.project_memberships.create!(user: @admin)

    patch "/projects/#{project.id}/people/roles/#{single.id}", params: { role: "member" }
    assert_redirected_to "/projects/#{project.id}/people"
    assert_equal I18n.t("flash.people.last_admin_role"), flash[:alert]
    assert single.reload.admin?

    patch "/api/v1/projects/#{project.id}/people/#{@admin.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "last_admin", corps["error"]["code"]
    assert single.reload.admin?
  end

  test "la garde vit dans le modèle : tout chemin d'écriture la rencontre" do
    single = memberships(:one_wallonie)
    assert_not single.update(role: "member")
    assert single.last_admin_refused?
    assert_raises(ActiveRecord::RecordInvalid) { single.update!(role: "member") }
    assert single.reload.admin?
  end

  test "/interface_grants n'attribue plus de lentille à quelqu'un d'un autre hub" do
    foreign = User.create!(email_address: "zoe@exemple.org", first_name: "Zoé", last_name: "Martin", password: "secret-secret-1")
    @other_hub.memberships.create!(user: foreign, role: "member")
    token = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    assert_no_difference -> { InterfaceGrant.count } do
      post "/api/v1/interface_grants", params: { interface_grant: { user_id: foreign.id, interface: "administratio" } },
                                       headers: { "Authorization" => "Bearer #{token.raw_token}" }
    end
    assert_response :not_found
  end
end
