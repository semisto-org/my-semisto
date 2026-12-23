require "test_helper"

# v2 (C5) : les Réglages du hub en React, Personnes et Groupes
# (`/api/v1/my/hub/reglages/…`). Garde admin partout, isolation par les
# adhésions du hub, et les gestes qui manquaient à l'API (lentilles, avatar,
# lien de connexion) passent par les mêmes méthodes que la v1.
class ApiMyHubReglagesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  BASE = "/api/v1/my/hub/reglages".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @adhesion = memberships(:two_wallonie)
  end

  def corps = JSON.parse(response.body)

  def image_signee(par: @admin, hub: @hub, type: "image/png")
    png = "\x89PNG\r\n\x1A\n".b + ("\x00" * 64)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: "avatar.png", content_type: type,
                                           metadata: { "api_upload" => { "user_id" => par.id, "hub_id" => hub.id } }).signed_id
  end

  test "un membre non admin : 403 partout, rien n'est écrit" do
    sign_in_as @membre
    post switch_hub_path(@hub)
    get "#{BASE}/personnes"
    assert_response :forbidden
    get "#{BASE}/groupes"
    assert_response :forbidden
    assert_no_difference -> { InterfaceGrant.count } do
      post "#{BASE}/personnes/#{memberships(:one_wallonie).id}/lentilles", params: { lentille: "administratio" }, headers: MEME_ORIGINE
    end
    assert_response :forbidden
  end

  test "Personnes : la navigation, les personnes du hub seulement, leurs lentilles gouvernées d'ici" do
    InterfaceGrant.create!(user: @membre, interface: "contacto", hub: @hub, granted_by: @admin)
    InterfaceGrant.create!(user: @membre, interface: "academio", hub: @autre_hub, granted_by: @admin)
    etranger = User.create!(email_address: "eve@exemple.org", first_name: "Ève", last_name: "Dupont", password: "secret-secret-1")
    @autre_hub.memberships.create!(user: etranger, role: "member")

    get "#{BASE}/personnes"
    assert_response :success
    p = corps["hub_reglages_personnes"]
    assert_equal @hub.name, p["hub"]["nom"]
    entrees = p["navigation"].flat_map { |g| g["entrees"] }
    assert_equal "/app/hub/reglages/personnes", entrees.find { |e| e["cle"] == "personnes" }["url"]
    assert_equal "/app/hub/reglages/groupes", entrees.find { |e| e["cle"] == "groupes" }["url"]
    assert_equal "/app/hub/settings", entrees.find { |e| e["cle"] == "general" }["url"]

    ids = p["personnes"].map { |x| x["user_id"] }
    assert_includes ids, @membre.id
    assert_not_includes ids, etranger.id
    ligne = p["personnes"].find { |x| x["user_id"] == @membre.id }
    assert_equal @adhesion.id, ligne["membership_id"]
    assert_equal [ "contacto" ], ligne["lentilles"], "le grant d'un autre hub ne se lit pas ici"
    assert_equal "member", ligne["role"]
    assert_equal false, ligne["moi"]
    assert_nil ligne["avatar_url"]
    moi = p["personnes"].find { |x| x["user_id"] == @admin.id }
    assert moi["moi"]
    assert moi["seul_admin"]
    assert_equal %w[financio administratio contacto conceptio academio mail], p["lentilles"].map { |l| l["cle"] }
    assert p["projets"].all? { |pr| @hub.projects.active.where(is_template: false).exists?(pr["id"]) }
  end

  # Règles portées de l'écran v1 « Personnes et rôles » (qui redirige maintenant vers l'écran React) :
  # chaque ligne de ce que la v1 montrait par personne vient de cette réponse.
  test "Personnes : le nom complet, l'e-mail de connexion et la présence « Vu en ligne » (jamais le prénom seul)" do
    @membre.update!(first_name: "Marie-Claire", last_name: "Van den Berg")
    @admin.update_column(:last_seen_at, 3.days.ago)
    @membre.update_column(:last_seen_at, nil)

    get "#{BASE}/personnes"
    lignes = corps["hub_reglages_personnes"]["personnes"].index_by { |x| x["user_id"] }
    assert_equal "Marie-Claire Van den Berg", lignes[@membre.id]["nom"]
    assert_equal @membre.email_address, lignes[@membre.id]["email"], "l'e-mail DE CONNEXION, pas celui d'un contact"
    assert_equal "Vu en ligne : jamais", lignes[@membre.id]["vu"]
    assert_match(/\AVu en ligne : il y a /, lignes[@admin.id]["vu"])
  end

  test "Personnes : les accès offerts sont ceux que le hub gouverne, nommés en français, sans In Situ, Nurserio, Planto ni Builder" do
    get "#{BASE}/personnes"
    lentilles = corps["hub_reglages_personnes"]["lentilles"]
    assert_equal({ "financio" => "Finances", "administratio" => "Administratif", "contacto" => "Contacts",
                   "conceptio" => "Design Labs Dashboard", "academio" => "Academy", "mail" => "Mail" },
                 lentilles.to_h { |l| [ l["cle"], l["libelle"] ] })
    assert_empty(%w[in_situ nurserio planto builder] & lentilles.map { |l| l["cle"] })
    assert_no_match(/Administratio\b|Contacto\b|\bPlanto\b|Conceptio\b|Academio\b/, lentilles.map { |l| l["libelle"] }.join(" "))
  end

  test "Personnes : « dans quels projets ? » offre les projets actifs du hub, ni modèle, ni archivé, ni d'un autre hub" do
    actif = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)
    modele = Project.create!(hub: @hub, name: "Gabarit", kind: "circle", creator: @admin, is_template: true)
    archive = Project.create!(hub: @hub, name: "Vieux chantier", kind: "circle", creator: @admin)
    archive.archive!
    ailleurs = Project.create!(hub: @autre_hub, name: "Chantier catalan", kind: "circle", creator: @admin)

    get "#{BASE}/personnes"
    ids = corps["hub_reglages_personnes"]["projets"].map { |pr| pr["id"] }
    assert_includes ids, actif.id
    assert_not_includes ids, modele.id
    assert_not_includes ids, archive.id
    assert_not_includes ids, ailleurs.id
  end

  test "Personnes : chaque projet de l'étape porte la couleur de son pôle (la pastille de la v1), prune sans pôle" do
    pole = @hub.poles.find_by(canonical_key: "academy") || @hub.poles.create!(label: "Academy", canonical_key: "academy")
    avec_pole = Project.create!(hub: @hub, name: "Cursus 2027", kind: "circle", creator: @admin, pole: pole)
    sans_pole = Project.create!(hub: @hub, name: "Sans pôle", kind: "circle", creator: @admin)

    get "#{BASE}/personnes"
    lignes = corps["hub_reglages_personnes"]["projets"].index_by { |pr| pr["id"] }
    assert_equal DashboardHelper::POLE_HEX["academy"], lignes[avec_pole.id]["couleur"]
    assert_equal "#5b5781", lignes[sans_pole.id]["couleur"]
  end

  test "Personnes : un avatar dont le fichier manque sur le disque ne fait pas échouer la liste (la pastille d'initiales prend le relais)" do
    @membre.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    blob = @membre.avatar.blob
    blob.service.delete(blob.key) # orphelin : blob en base, fichier absent du disque

    get "#{BASE}/personnes"
    assert_response :success
    ligne = corps["hub_reglages_personnes"]["personnes"].find { |x| x["user_id"] == @membre.id }
    assert ligne["avatar_url"].present?, "l'adresse de l'image est donnée ; c'est l'écran qui retombe sur les initiales si elle échoue"
  end

  test "Personnes : la période calme est dite à l'écran avant d'inviter, et se lève après" do
    travel_to Date.new(2026, 8, 25) do
      sign_in_as @admin
      post switch_hub_path(@hub)
      get "#{BASE}/personnes"
      assert_equal true, corps["hub_reglages_personnes"]["periode_calme"]
    end
    travel_to Date.new(2026, 9, 5) do
      sign_in_as @admin
      post switch_hub_path(@hub)
      get "#{BASE}/personnes"
      assert_equal false, corps["hub_reglages_personnes"]["periode_calme"]
    end
  end

  test "accorder puis retirer une lentille : même grant tracé, deux Event" do
    assert_difference -> { InterfaceGrant.count } => 1, -> { Event.where(action: "interface_grant_granted").count } => 1 do
      post "#{BASE}/personnes/#{@adhesion.id}/lentilles", params: { lentille: "administratio" }, headers: MEME_ORIGINE
    end
    assert_response :created
    assert_equal [ "administratio" ], corps["personne"]["lentilles"]
    grant = InterfaceGrant.last
    assert_equal [ @hub.id, @admin.id ], [ grant.hub_id, grant.granted_by_id ]

    post "#{BASE}/personnes/#{@adhesion.id}/lentilles", params: { lentille: "administratio" }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "already_granted", corps["error"]["code"]

    assert_difference -> { InterfaceGrant.count } => -1, -> { Event.where(action: "interface_grant_revoked").count } => 1 do
      delete "#{BASE}/personnes/#{@adhesion.id}/lentilles/administratio", headers: MEME_ORIGINE
    end
    assert_response :success
    assert_equal [], corps["personne"]["lentilles"]

    delete "#{BASE}/personnes/#{@adhesion.id}/lentilles/administratio", headers: MEME_ORIGINE
    assert_response :not_found
  end

  test "une lentille gelée ou inconnue ne s'attribue pas d'ici" do
    %w[planto builder nurserio projecto inexistante].each do |cle|
      assert_no_difference -> { InterfaceGrant.count } do
        post "#{BASE}/personnes/#{@adhesion.id}/lentilles", params: { lentille: cle }, headers: MEME_ORIGINE
      end
      assert_response :unprocessable_content
      assert_equal "unknown_lens", corps["error"]["code"]
    end
  end

  test "une adhésion d'un autre hub : 404, rien n'est écrit" do
    etrangere = memberships(:one_catalunya)
    assert_no_difference -> { InterfaceGrant.count } do
      post "#{BASE}/personnes/#{etrangere.id}/lentilles", params: { lentille: "administratio" }, headers: MEME_ORIGINE
    end
    assert_response :not_found
    put "#{BASE}/personnes/#{etrangere.id}/avatar", params: { avatar: image_signee }, headers: MEME_ORIGINE
    assert_response :not_found
    assert_no_enqueued_emails do
      post "#{BASE}/personnes/#{etrangere.id}/lien-connexion", headers: MEME_ORIGINE
    end
    assert_response :not_found
  end

  test "un grant hub-scopé d'un AUTRE hub ne se retire pas d'ici" do
    InterfaceGrant.create!(user: @membre, interface: "contacto", hub: @autre_hub, granted_by: @admin)
    assert_no_difference -> { InterfaceGrant.count } do
      delete "#{BASE}/personnes/#{@adhesion.id}/lentilles/contacto", headers: MEME_ORIGINE
    end
    assert_response :not_found
  end

  test "l'avatar : posé depuis un envoi direct à moi pour ce hub, borné aux images" do
    put "#{BASE}/personnes/#{@adhesion.id}/avatar", params: { avatar: image_signee }, headers: MEME_ORIGINE
    assert_response :success
    assert @membre.reload.avatar.attached?
    assert corps["personne"]["avatar_url"].present?

    # Le blob d'un autre (ou réservé pour un autre hub) ne s'attache pas.
    put "#{BASE}/personnes/#{@adhesion.id}/avatar", params: { avatar: image_signee(par: @membre) }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps["error"]["code"]
    put "#{BASE}/personnes/#{@adhesion.id}/avatar", params: { avatar: image_signee(hub: @autre_hub) }, headers: MEME_ORIGINE
    assert_equal "invalid_signed_id", corps["error"]["code"]

    # Un PDF n'est pas un avatar, l'ancien reste.
    pdf = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4"), filename: "x.pdf", content_type: "application/pdf",
                                                 metadata: { "api_upload" => { "user_id" => @admin.id, "hub_id" => @hub.id } }).signed_id
    put "#{BASE}/personnes/#{@adhesion.id}/avatar", params: { avatar: pdf }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_avatar", corps["error"]["code"]
    assert_equal "image/png", @membre.reload.avatar.content_type
  end

  test "le lien de connexion : depuis l'écran, le même e-mail que la v1" do
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @membre, { from_admin: true } ] do
      post "#{BASE}/personnes/#{@adhesion.id}/lien-connexion", headers: MEME_ORIGINE
    end
    assert_response :accepted
    assert_equal @membre.full_name, corps["envoye_a"]
  end

  test "le lien de connexion est refusé à un jeton Bearer (porte d'authentification)" do
    jeton = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    assert_no_enqueued_emails do
      post "#{BASE}/personnes/#{@adhesion.id}/lien-connexion", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
    assert_response :forbidden
    assert_equal "screen_only", corps["error"]["code"]
  end

  test "Groupes : les groupes du hub, leurs membres et les personnes du hub" do
    groupe = @hub.groups.create!(name: "Équipe design")
    groupe.ajouter_membres!([ @membre.id ])
    @autre_hub.groups.create!(name: "Ailleurs")

    get "#{BASE}/groupes"
    assert_response :success
    g = corps["hub_reglages_groupes"]
    assert_equal [ "Équipe design" ], g["groupes"].map { |x| x["nom"] }
    assert_equal [ @membre.id ], g["groupes"].first["membres"].map { |m| m["user_id"] }
    assert_equal @hub.memberships.count, g["personnes"].size
  end

  # La garde manquante de la v1 : « Membre » dans le menu de rôle laissait le
  # hub sans admin.
  test "le dernier admin ne redevient pas membre (API et écran v1)" do
    seul = memberships(:one_wallonie)
    patch "/api/v1/hub_settings/people/#{seul.id}/role", params: { role: "member" }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "last_admin", corps["error"]["code"]
    assert seul.reload.admin?

    patch "/hub_settings/people/#{seul.id}/role", params: { role: "member" }
    assert_redirected_to "/hub_settings/people"
    assert seul.reload.admin?

    # Avec un second admin, le premier peut redevenir membre.
    @adhesion.update!(role: "admin")
    patch "/api/v1/hub_settings/people/#{seul.id}/role", params: { role: "member" }, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "member", seul.reload.role
  end

  test "le dernier admin ne redevient pas membre par l'écran Personnes d'un projet (v1 et API)" do
    seul = memberships(:one_wallonie)
    projet = @hub.projects.create!(name: "Verger partagé", kind: "circle", creator: @admin, status: "active")
    projet.project_memberships.create!(user: @admin)

    patch "/projects/#{projet.id}/people/roles/#{seul.id}", params: { role: "member" }
    assert_redirected_to "/projects/#{projet.id}/people"
    assert_equal I18n.t("flash.people.last_admin_role"), flash[:alert]
    assert seul.reload.admin?

    patch "/api/v1/projects/#{projet.id}/people/#{@admin.id}/role", params: { role: "member" }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "last_admin", corps["error"]["code"]
    assert seul.reload.admin?
  end

  test "la garde vit dans le modèle : tout chemin d'écriture la rencontre" do
    seul = memberships(:one_wallonie)
    assert_not seul.update(role: "member")
    assert seul.dernier_admin_refuse?
    assert_raises(ActiveRecord::RecordInvalid) { seul.update!(role: "member") }
    assert seul.reload.admin?
  end

  test "/interface_grants n'attribue plus de lentille à quelqu'un d'un autre hub" do
    etranger = User.create!(email_address: "zoe@exemple.org", first_name: "Zoé", last_name: "Martin", password: "secret-secret-1")
    @autre_hub.memberships.create!(user: etranger, role: "member")
    jeton = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    assert_no_difference -> { InterfaceGrant.count } do
      post "/api/v1/interface_grants", params: { interface_grant: { user_id: etranger.id, interface: "administratio" } },
                                       headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
    assert_response :not_found
  end
end
