require "test_helper"

# v2, « Réglages du projet » (GET /api/v1/my/projects/:id/settings) et les
# gestes que l'écran envoie, avec les règles de la v1 :
# - l'écran est un réglage : admin du projet ou du hub (`manageable_by?`) ;
#   un « Membre », ou un membre du hub sur un projet ouvert à tous, 403 ;
# - nom, description, accès, archiver et désarchiver par PATCH /projects/:id ;
# - les onglets s'affichent ou se masquent par PATCH /projects/:id/tools/:tool_id ;
# - les dates, le pôle et la veille de Nova par PATCH /projects/:id ; les outils
#   se nomment, se réordonnent (PATCH …/tools/reorder), s'ajoutent et se retirent ;
# - jeter : admin du hub seulement, jamais le QG ;
# - un projet d'un hub dont je ne suis pas membre : 404.
class ApiMyProjectSettingsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = projet("Verger", role: "admin")
    sign_in_as @moi
  end

  def projet(nom, role: nil, hub: @hub, **attrs)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
      p.project_memberships.find_or_create_by!(user: @autre)
      p.project_memberships.find_or_create_by!(user: @moi).update!(role: role) if role
      %w[message_board todoset vault schedule].each { |k| p.install_tool!(kind: k, creator: @autre) }
      p
    end
  end

  def lire(p)
    get "/api/v1/my/projects/#{p.id}/settings"
    JSON.parse(response.body)
  end

  def ecrire(verbe, chemin, params = {})
    send(verbe, "/api/v1#{chemin}", params: params, headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json)
  end

  test "un admin du projet lit ses réglages : nom, description, accès, onglets sans le calendrier" do
    @projet.update!(description: "<p>Un <strong>verger</strong> haute tige.</p>", access: "invite_only")
    corps = lire(@projet)
    assert_response :success
    r = corps["project_settings"]
    assert_equal "Verger", r["projet"]["name"]
    assert_equal "invite_only", r["projet"]["access"]
    assert r["projet"]["description_editable"]
    assert_includes r["projet"]["description_html"], "<strong>verger</strong>"
    assert_equal %w[message_board todoset vault], r["outils"].map { _1["kind"] }
    assert(r["outils"].all? { _1["enabled"] })
    assert r["peut_archiver"]
    assert_not r["peut_jeter"], "jeter est un geste d'admin du hub"
    assert_equal 30, r["corbeille_jours"]
  end

  test "un Membre du projet, ou un membre du hub sur un projet ouvert à tous : 403" do
    membre = projet("Haie", role: "member")
    lire(membre)
    assert_response :forbidden
    assert_equal "project_admins_only", JSON.parse(response.body).dig("error", "code")

    ouvert = projet("Ouvert", access: "all_access")
    lire(ouvert)
    assert_response :forbidden

    ecrire(:patch, "/projects/#{ouvert.id}", access: "invite_only")
    assert_response :forbidden
    assert_equal "all_access", ouvert.reload.access
  end

  test "PATCH /projects/{id} : une description avec une vidéo brute s'édite, la vidéo ressort intacte et aucune balise brute du client n'est écrite" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    @projet.update!(description: "<p>Avant</p>")
    ActionText::RichText.where(record: @projet, name: "description").update_all(body: %(<p>Avant</p>#{video}))
    edition = lire(@projet).dig("project_settings", "projet")
    assert edition["description_editable"]
    assert_includes edition["description_source_html"], "<bloc-garde"
    assert_not_includes edition["description_source_html"], "<video", "l'éditeur ne reçoit jamais la balise"

    ecrire(:patch, "/projects/#{@projet.id}", name: "Verger bis", description: edition["description_source_html"].sub("Avant", "Après"))
    assert_response :success
    assert_includes @projet.reload.description.body.to_html, "Après"
    assert_includes @projet.description.body.to_html, video, "le bloc gardé revient tel que stocké"

    ecrire(:patch, "/projects/#{@projet.id}", description: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>))
    assert_response :success
    html = @projet.reload.description.body.to_html
    assert_no_match(/<iframe|<video/, html, "ni le bloc retiré ni une balise brute du client")
  end

  test "PATCH /projects/{id} : écrire access est un geste de l'écran, un jeton Bearer est refusé" do
    memberships(:one_wallonie).update_column(:role, "admin")
    ouvert = projet("Ouvert", access: "all_access")
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "admin", scopes: %w[projecto])
    sign_out
    patch "/api/v1/projects/#{ouvert.id}", params: { access: "invite_only" }, as: :json,
          headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "all_access", ouvert.reload.access

    patch "/api/v1/projects/#{ouvert.id}", params: { name: "Ouvert bis" }, as: :json,
          headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
  end

  test "un admin du hub règle tout projet, et peut le jeter ; jamais le QG" do
    memberships(:one_wallonie).update_column(:role, "admin")
    ouvert = projet("Ouvert", access: "all_access")
    r = lire(ouvert)["project_settings"]
    assert r["peut_jeter"]

    ecrire(:post, "/projects/#{ouvert.id}/trash")
    assert_response :no_content
    assert_equal "trashed", ouvert.reload.status

    hq = @hub.ensure_hq!(@moi)
    r = lire(hq)["project_settings"]
    assert_not r["peut_archiver"]
    assert_not r["peut_jeter"]
    ecrire(:post, "/projects/#{hq.id}/trash")
    assert_response :unprocessable_content

    # Le QG reste ouvert à tout le hub : le demander sur invitation est un refus
    # nommé, pas un 200 que le modèle aurait défait en silence.
    ecrire(:patch, "/projects/#{hq.id}", access: "invite_only")
    assert_response :unprocessable_content
    assert_equal "hq_access_fixed", JSON.parse(response.body).dig("error", "code")
    assert_equal "all_access", hq.reload.access
    ecrire(:patch, "/projects/#{hq.id}", access: "all_access", name: hq.name)
    assert_response :success
  end

  test "un admin du projet qui n'est pas admin du hub ne jette pas" do
    ecrire(:post, "/projects/#{@projet.id}/trash")
    assert_response :forbidden
    assert_equal "active", @projet.reload.status
  end

  test "nom, description, accès, archiver puis désarchiver : les gestes de l'écran" do
    ecrire(:patch, "/projects/#{@projet.id}", name: "Verger du Nord", description: "<p>Plantation en <em>mars</em>.</p>")
    assert_response :success
    assert_equal "Verger du Nord", @projet.reload.name
    assert_includes @projet.description.body.to_html, "<em>mars</em>"

    ecrire(:patch, "/projects/#{@projet.id}", access: "all_access")
    assert_equal "all_access", @projet.reload.access

    ecrire(:patch, "/projects/#{@projet.id}", status: "archived")
    assert_response :success
    assert_equal "archived", @projet.reload.status
    assert lire(@projet)["project_settings"]["projet"]["archived"]

    ecrire(:patch, "/projects/#{@projet.id}", status: "active")
    assert_response :success
    assert_equal "active", @projet.reload.status
  end

  test "masquer puis réafficher un onglet" do
    outil = @projet.tools.find_by!(kind: "vault")
    ecrire(:patch, "/projects/#{@projet.id}/tools/#{outil.id}", enabled: false)
    assert_response :success
    assert_not outil.reload.enabled
    assert_not lire(@projet)["project_settings"]["outils"].find { _1["id"] == outil.id }["enabled"]

    ecrire(:patch, "/projects/#{@projet.id}/tools/#{outil.id}", enabled: true)
    assert outil.reload.enabled
  end

  test "les réglages disent les dates, le pôle, la veille de Nova, les outils ajoutables" do
    pole = @hub.poles.create!(label: "Jardin", canonical_key: "garden", position: 0, enabled: true)
    @hub.poles.create!(label: "Éteint", canonical_key: "off", position: 1, enabled: false)
    @projet.update!(starts_on: "2026-03-01", pole: pole, nova_watch: true)
    r = lire(@projet)["project_settings"]
    assert_equal "2026-03-01", r.dig("projet", "starts_on")
    assert_nil r.dig("projet", "ends_on")
    assert_equal pole.id, r.dig("projet", "pole_id")
    assert r.dig("projet", "nova_watch")
    assert_equal [ [ pole.id, "Jardin" ] ], r["poles"].map { [ _1["id"], _1["label"] ] }
    # Messages, tâches et documents sont posés : restent le tableau de cartes, le
    # reporting, la rétrospective, la carte du Designer et le lien externe.
    assert_equal %w[card_table designer_map external_link reporting retrospective], r["ajoutables"].map { _1["kind"] }.sort
    assert r["ajoutables"].find { _1["kind"] == "external_link" }["url_required"]
    assert r["ajoutables"].find { _1["kind"] == "designer_map" }["url_required"]
    assert_not r["ajoutables"].find { _1["kind"] == "card_table" }["url_required"]
    assert_not r["ajoutables"].find { _1["kind"] == "reporting" }["url_required"]
    assert_not r["ajoutables"].find { _1["kind"] == "retrospective" }["url_required"]
    vault = r["outils"].find { _1["kind"] == "vault" }
    assert_equal "Docs et fichiers", vault["default_name"]
    assert_equal "", vault["custom_name"]
    assert_equal @projet.tools.find(vault["id"]).removable?, vault["removable"]
  end

  test "dates, pôle et veille de Nova : un champ date vidé efface la date" do
    pole = @hub.poles.create!(label: "Jardin", canonical_key: "garden", position: 0, enabled: true)
    ecrire(:patch, "/projects/#{@projet.id}", starts_on: "2026-03-01", ends_on: "2026-09-30", pole_id: pole.id, nova_watch: true)
    assert_response :success
    @projet.reload
    assert_equal Date.new(2026, 3, 1), @projet.starts_on
    assert_equal Date.new(2026, 9, 30), @projet.ends_on
    assert_equal pole, @projet.pole
    assert @projet.nova_watch

    ecrire(:patch, "/projects/#{@projet.id}", ends_on: "", pole_id: nil)
    assert_response :success
    @projet.reload
    assert_nil @projet.ends_on
    assert_nil @projet.pole_id
  end

  test "un Membre du projet ne change ni les dates ni les outils" do
    membre = projet("Haie", role: "member")
    ecrire(:patch, "/projects/#{membre.id}", starts_on: "2026-03-01")
    assert_response :forbidden
    ecrire(:post, "/projects/#{membre.id}/tools", kind: "external_link", url: "https://exemple.org")
    assert_response :forbidden
    assert_nil membre.reload.starts_on
  end

  test "renommer, réordonner, ajouter puis retirer un lien externe" do
    messages = @projet.tools.find_by!(kind: "message_board")
    docs = @projet.tools.find_by!(kind: "vault")
    ecrire(:patch, "/projects/#{@projet.id}/tools/#{messages.id}", name: "Discussions")
    assert_response :success
    outils = lire(@projet)["project_settings"]["outils"]
    assert_equal "Discussions", outils.find { _1["id"] == messages.id }["name"]
    assert_equal "Discussions", outils.find { _1["id"] == messages.id }["custom_name"]

    ecrire(:patch, "/projects/#{@projet.id}/tools/#{messages.id}", name: "")
    assert_equal "", lire(@projet)["project_settings"]["outils"].find { _1["id"] == messages.id }["custom_name"]

    ordre = lire(@projet)["project_settings"]["outils"].map { _1["id"] }
    voulu = [ docs.id ] + (ordre - [ docs.id ])
    ecrire(:patch, "/projects/#{@projet.id}/tools/reorder", order: voulu.each_with_index.map { |id, i| { id: id, column: 0, position: i } })
    assert_response :no_content
    assert_equal voulu, lire(@projet)["project_settings"]["outils"].map { _1["id"] }

    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "external_link")
    assert_response :unprocessable_content
    assert_equal "url_required", JSON.parse(response.body).dig("error", "code")

    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "external_link", name: "Plan du site", url: "https://exemple.org/plan")
    assert_response :created
    lien = lire(@projet)["project_settings"]["outils"].find { _1["kind"] == "external_link" }
    assert_equal "Plan du site", lien["name"]
    assert_equal "https://exemple.org/plan", lien["url"]
    assert lien["removable"]

    ecrire(:delete, "/projects/#{@projet.id}/tools/#{lien["id"]}")
    assert_response :no_content
    assert_nil lire(@projet)["project_settings"]["outils"].find { _1["kind"] == "external_link" }
  end

  test "la rétrospective s'ajoute depuis l'écran, une seule fois, puis sort des outils ajoutables" do
    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "retrospective")
    assert_response :created
    r = lire(@projet)["project_settings"]
    assert_equal 1, r["outils"].count { _1["kind"] == "retrospective" }
    assert_not_includes r["ajoutables"].map { _1["kind"] }, "retrospective"
  end

  test "un tableau de cartes et le reporting s'ajoutent une fois, puis sortent des outils ajoutables" do
    %w[card_table reporting].each do |kind|
      ecrire(:post, "/projects/#{@projet.id}/tools", kind: kind)
      assert_response :created
    end
    r = lire(@projet)["project_settings"]
    assert_equal 1, r["outils"].count { _1["kind"] == "card_table" }
    assert_equal 1, r["outils"].count { _1["kind"] == "reporting" }
    assert_not_includes r["ajoutables"].map { _1["kind"] }, "card_table"
    assert_not_includes r["ajoutables"].map { _1["kind"] }, "reporting"
  end

  test "une carte du Designer s'ajoute avec son adresse ; sans adresse ou avec une autre adresse : 422" do
    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "designer_map")
    assert_response :unprocessable_content
    assert_equal "url_required", JSON.parse(response.body).dig("error", "code")

    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "designer_map", url: "https://exemple.org/pas-une-carte")
    assert_response :unprocessable_content
    assert_equal 0, @projet.tools.where(kind: "designer_map").count

    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "designer_map", url: "https://designer.semisto.org/maps/42")
    assert_response :created
    # Plusieurs cartes sont normales : l'outil reste ajoutable.
    assert_includes lire(@projet)["project_settings"]["ajoutables"].map { _1["kind"] }, "designer_map"
  end

  test "l'accueil dit si les réglages s'ouvrent" do
    get "/api/v1/my/projects/#{@projet.id}/home"
    assert JSON.parse(response.body).dig("project_home", "projet", "gerer")
    membre = projet("Haie", role: "member")
    get "/api/v1/my/projects/#{membre.id}/home"
    assert_not JSON.parse(response.body).dig("project_home", "projet", "gerer")
  end

  test "un projet d'un autre hub : 404 ; sans session : 401" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @autre)
    memberships(:one_catalunya).delete
    lire(ailleurs)
    assert_response :not_found
    sign_out
    lire(@projet)
    assert_response :unauthorized
  end

  # ── L'image du projet ──────────────────────────────────────────────────────

  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  def envoi(octets = PNG, nom: "verger.png", type: "image/png", user: @moi, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "l'image : posée par un envoi direct, lue dans les réglages, remplacée puis retirée" do
    assert_nil lire(@projet).dig("project_settings", "projet", "image_url")

    ecrire(:patch, "/projects/#{@projet.id}", icon: envoi)
    assert_response :success
    assert @projet.reload.icon.attached?
    assert_match(%r{\A/}, lire(@projet).dig("project_settings", "projet", "image_url"))

    ancien = @projet.icon.blob_id
    ecrire(:patch, "/projects/#{@projet.id}", icon: envoi(PNG, nom: "autre.png"))
    assert_response :success
    assert_not_equal ancien, @projet.reload.icon.blob_id

    ecrire(:patch, "/projects/#{@projet.id}", remove_icon: true)
    assert_response :success
    assert_not @projet.reload.icon.attached?
    assert_nil lire(@projet).dig("project_settings", "projet", "image_url")
  end

  test "l'image : un fichier qui n'est pas une image, ou un envoi qui n'est pas le mien, est refusé" do
    ecrire(:patch, "/projects/#{@projet.id}", icon: envoi("du texte", nom: "note.txt", type: "text/plain"))
    assert_response :unprocessable_content
    assert_not @projet.reload.icon.attached?

    ecrire(:patch, "/projects/#{@projet.id}", icon: envoi(PNG, user: @autre))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
    assert_not @projet.reload.icon.attached?
  end

  test "l'image : un Membre du projet ne la change pas" do
    membre = projet("Haie", role: "member")
    ecrire(:patch, "/projects/#{membre.id}", icon: envoi)
    assert_response :forbidden
    assert_not membre.reload.icon.attached?
  end

  # ── Les réglages d'une instance d'outil ────────────────────────────────────

  test "un outil : son nom, l'adresse et la phrase d'un lien externe se règlent, les cases du type se lisent" do
    messages = @projet.tools.find_by!(kind: "message_board")
    ecrire(:post, "/projects/#{@projet.id}/tools", kind: "external_link", name: "Drive", url: "https://exemple.org/a")
    lien = @projet.tools.find_by!(kind: "external_link")

    outils = lire(@projet)["project_settings"]["outils"]
    rendu = outils.find { _1["id"] == lien.id }
    assert_equal [ true, "" ], [ rendu["url_kind"], rendu["description"] ]
    assert_equal [ false, nil, [] ], outils.find { _1["id"] == messages.id }.values_at("url_kind", "description", "reglages")

    ecrire(:patch, "/projects/#{@projet.id}/tools/#{lien.id}", name: "Drive Semisto", url: "https://exemple.org/b", description: "Les devis 2026.")
    assert_response :success
    lien.reload
    assert_equal [ "Drive Semisto", "https://exemple.org/b", "Les devis 2026." ], [ lien.name, lien.url, lien.description ]
    assert_equal "Les devis 2026.", lire(@projet)["project_settings"]["outils"].find { _1["id"] == lien.id }["description"]

    ecrire(:patch, "/projects/#{@projet.id}/tools/#{lien.id}", url: "")
    assert_response :unprocessable_content
    assert_equal "https://exemple.org/b", lien.reload.url
  end

  test "un outil vide se retire, un outil qui porte du travail se refuse sous un code nommé" do
    messages = @projet.tools.find_by!(kind: "message_board")
    assert lire(@projet)["project_settings"]["outils"].find { _1["id"] == messages.id }["removable"]
    Current.set(user: @autre, hub: @hub) do
      Recording.compose!(bucket: @projet, creator: @autre, parent: messages.root_recording, recordable: Message.new, title: "Point météo")
    end
    assert_not lire(@projet)["project_settings"]["outils"].find { _1["id"] == messages.id }["removable"]

    ecrire(:delete, "/projects/#{@projet.id}/tools/#{messages.id}")
    assert_response :unprocessable_content
    assert_equal "tool_not_empty", JSON.parse(response.body).dig("error", "code")
    assert @projet.tools.exists?(messages.id)
  end

  def blob_png(nom)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: nom, content_type: "image/png")
  end

  def envoi_direct(octets: "carte du verger", user: @moi)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "carte.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "une description à fichiers joints se reprend dans l'éditeur : fichier gardé, neuf pris, étranger retiré" do
    gardee = blob_png("plan.png")
    etrangere = blob_png("autre.png")
    @projet.update!(description: %(<p>Le plan</p><action-text-attachment sgid="#{gardee.attachable_sgid}"></action-text-attachment>))

    r = lire(@projet)["project_settings"]["projet"]
    assert r["description_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(r["description_source_html"]).css("action-text-attachment[sgid]").size

    corps = r["description_source_html"] +
            %(<action-text-attachment signed-id="#{envoi_direct}"></action-text-attachment>) +
            %(<action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment>)
    ecrire(:patch, "/projects/#{@projet.id}", description: corps)
    assert_response :success
    assert_equal %w[plan.png carte.txt], @projet.reload.description.body.attachments.map { _1.attachable.filename.to_s }

    ecrire(:patch, "/projects/#{@projet.id}", description: %(<p>Sans fichier</p>))
    assert_response :success
    assert_equal 0, @projet.reload.description.body.attachments.size
  end

  test "une description : le fichier d'une autre personne est refusé en 422 sur le champ description" do
    ecrire(:patch, "/projects/#{@projet.id}", description: %(<p>x</p><action-text-attachment signed-id="#{envoi_direct(user: @autre)}"></action-text-attachment>))
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal "invalid_signed_id", erreur["code"]
    assert_equal "description", erreur["field"]
  end

  def en_bearer(verbe, chemin, params)
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "admin", scopes: %w[projecto])
    sign_out
    send(verbe, "/api/v1#{chemin}", params: params, as: :json, headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s })
  end

  test "PATCH /projects/{id} par jeton Bearer : un sgid étranger est retiré, un fichier réservé dans un autre hub est refusé" do
    etrangere = blob_png("autre.png")
    en_bearer(:patch, "/projects/#{@projet.id}", description: %(<p>x</p><action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal 0, @projet.reload.description.body.attachments.size

    autre_hub = hubs(:catalunya)
    blob = ApiDirectUpload.reserve!(user: @moi, hub: autre_hub, filename: "ailleurs.txt", byte_size: 3,
                                    checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    blob.upload(StringIO.new("abc"))
    en_bearer(:patch, "/projects/#{@projet.id}", description: %(<p>y</p><action-text-attachment signed-id="#{blob.signed_id}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "POST /projects : la description passe par la même porte, un sgid étranger est retiré" do
    etrangere = blob_png("autre.png")
    ecrire(:post, "/projects", name: "Neuf", kind: "circle", description: %(<p>Plan</p><action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment><action-text-attachment signed-id="#{envoi_direct}"></action-text-attachment>))
    assert_response :created
    neuf = Project.find(JSON.parse(response.body)["project"]["id"])
    assert_equal %w[carte.txt], neuf.description.body.attachments.map { _1.attachable.filename.to_s }
  end
end
