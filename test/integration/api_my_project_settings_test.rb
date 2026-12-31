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
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @project = project("Verger", role: "admin")
    sign_in_as @me
  end

  def project(name, role: nil, hub: @hub, **attrs)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
      p.project_memberships.find_or_create_by!(user: @other_one)
      p.project_memberships.find_or_create_by!(user: @me).update!(role: role) if role
      %w[message_board todoset vault schedule].each { |k| p.install_tool!(kind: k, creator: @other_one) }
      p
    end
  end

  def read(p)
    get "/api/v1/my/projects/#{p.id}/settings"
    JSON.parse(response.body)
  end

  def write(verb, path, params = {})
    send(verb, "/api/v1#{path}", params: params, headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json)
  end

  test "un admin du projet lit ses réglages : nom, description, accès, onglets sans le calendrier" do
    @project.update!(description: "<p>Un <strong>verger</strong> haute tige.</p>", access: "invite_only")
    body = read(@project)
    assert_response :success
    r = body["project_settings"]
    assert_equal "Verger", r["project"]["name"]
    assert_equal "invite_only", r["project"]["access"]
    assert r["project"]["description_editable"]
    assert_includes r["project"]["description_html"], "<strong>verger</strong>"
    assert_equal %w[message_board todoset vault], r["tools"].map { _1["kind"] }
    assert(r["tools"].all? { _1["enabled"] })
    assert r["can_archive"]
    assert_not r["can_trash"], "jeter est un geste d'admin du hub"
    assert_equal 30, r["trash_days"]
  end

  test "un Membre du projet, ou un membre du hub sur un projet ouvert à tous : 403" do
    member = project("Haie", role: "member")
    read(member)
    assert_response :forbidden
    assert_equal "project_admins_only", JSON.parse(response.body).dig("error", "code")

    open = project("Ouvert", access: "all_access")
    read(open)
    assert_response :forbidden

    write(:patch, "/projects/#{open.id}", access: "invite_only")
    assert_response :forbidden
    assert_equal "all_access", open.reload.access
  end

  test "PATCH /projects/{id} : une description avec une vidéo brute s'édite, la vidéo ressort intacte et aucune balise brute du client n'est écrite" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    @project.update!(description: "<p>Avant</p>")
    ActionText::RichText.where(record: @project, name: "description").update_all(body: %(<p>Avant</p>#{video}))
    edition = read(@project).dig("project_settings", "project")
    assert edition["description_editable"]
    assert_includes edition["description_source_html"], "<bloc-garde"
    assert_not_includes edition["description_source_html"], "<video", "l'éditeur ne reçoit jamais la balise"

    write(:patch, "/projects/#{@project.id}", name: "Verger bis", description: edition["description_source_html"].sub("Avant", "Après"))
    assert_response :success
    assert_includes @project.reload.description.body.to_html, "Après"
    assert_includes @project.description.body.to_html, video, "le bloc gardé revient tel que stocké"

    write(:patch, "/projects/#{@project.id}", description: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>))
    assert_response :success
    html = @project.reload.description.body.to_html
    assert_no_match(/<iframe|<video/, html, "ni le bloc retiré ni une balise brute du client")
  end

  test "PATCH /projects/{id} : écrire access est un geste de l'écran, un jeton Bearer est refusé" do
    memberships(:one_wallonie).update_column(:role, "admin")
    open = project("Ouvert", access: "all_access")
    token = ApiToken.create!(user: @me, hub: @hub, name: "admin", scopes: %w[projecto])
    sign_out
    patch "/api/v1/projects/#{open.id}", params: { access: "invite_only" }, as: :json,
          headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "all_access", open.reload.access

    patch "/api/v1/projects/#{open.id}", params: { name: "Ouvert bis" }, as: :json,
          headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
  end

  test "un admin du hub règle tout projet, et peut le jeter ; jamais le QG" do
    memberships(:one_wallonie).update_column(:role, "admin")
    open = project("Ouvert", access: "all_access")
    r = read(open)["project_settings"]
    assert r["can_trash"]

    write(:post, "/projects/#{open.id}/trash")
    assert_response :no_content
    assert_equal "trashed", open.reload.status

    hq = @hub.ensure_hq!(@me)
    r = read(hq)["project_settings"]
    assert_not r["can_archive"]
    assert_not r["can_trash"]
    write(:post, "/projects/#{hq.id}/trash")
    assert_response :unprocessable_content

    # Le QG reste ouvert à tout le hub : le demander sur invitation est un refus
    # nommé, pas un 200 que le modèle aurait défait en silence.
    write(:patch, "/projects/#{hq.id}", access: "invite_only")
    assert_response :unprocessable_content
    assert_equal "hq_access_fixed", JSON.parse(response.body).dig("error", "code")
    assert_equal "all_access", hq.reload.access
    write(:patch, "/projects/#{hq.id}", access: "all_access", name: hq.name)
    assert_response :success
  end

  test "un admin du projet qui n'est pas admin du hub ne jette pas" do
    write(:post, "/projects/#{@project.id}/trash")
    assert_response :forbidden
    assert_equal "active", @project.reload.status
  end

  test "nom, description, accès, archiver puis désarchiver : les gestes de l'écran" do
    write(:patch, "/projects/#{@project.id}", name: "Verger du Nord", description: "<p>Plantation en <em>mars</em>.</p>")
    assert_response :success
    assert_equal "Verger du Nord", @project.reload.name
    assert_includes @project.description.body.to_html, "<em>mars</em>"

    write(:patch, "/projects/#{@project.id}", access: "all_access")
    assert_equal "all_access", @project.reload.access

    write(:patch, "/projects/#{@project.id}", status: "archived")
    assert_response :success
    assert_equal "archived", @project.reload.status
    assert read(@project)["project_settings"]["project"]["archived"]

    write(:patch, "/projects/#{@project.id}", status: "active")
    assert_response :success
    assert_equal "active", @project.reload.status
  end

  test "masquer puis réafficher un onglet" do
    tool = @project.tools.find_by!(kind: "vault")
    write(:patch, "/projects/#{@project.id}/tools/#{tool.id}", enabled: false)
    assert_response :success
    assert_not tool.reload.enabled
    assert_not read(@project)["project_settings"]["tools"].find { _1["id"] == tool.id }["enabled"]

    write(:patch, "/projects/#{@project.id}/tools/#{tool.id}", enabled: true)
    assert tool.reload.enabled
  end

  test "les réglages disent les dates, le pôle, la veille de Nova, les outils ajoutables" do
    pole = @hub.poles.create!(label: "Jardin", canonical_key: "garden", position: 0, enabled: true)
    @hub.poles.create!(label: "Éteint", canonical_key: "off", position: 1, enabled: false)
    @project.update!(starts_on: "2026-03-01", pole: pole, nova_watch: true)
    r = read(@project)["project_settings"]
    assert_equal "2026-03-01", r.dig("project", "starts_on")
    assert_nil r.dig("project", "ends_on")
    assert_equal pole.id, r.dig("project", "pole_id")
    assert r.dig("project", "nova_watch")
    assert_equal [ [ pole.id, "Jardin" ] ], r["poles"].map { [ _1["id"], _1["label"] ] }
    # Messages, tâches et documents sont posés : restent le tableau de cartes, le
    # reporting, la rétrospective, la carte du Designer et le lien externe.
    assert_equal %w[card_table designer_map external_link reporting retrospective], r["addable"].map { _1["kind"] }.sort
    assert r["addable"].find { _1["kind"] == "external_link" }["url_required"]
    assert r["addable"].find { _1["kind"] == "designer_map" }["url_required"]
    assert_not r["addable"].find { _1["kind"] == "card_table" }["url_required"]
    assert_not r["addable"].find { _1["kind"] == "reporting" }["url_required"]
    assert_not r["addable"].find { _1["kind"] == "retrospective" }["url_required"]
    vault = r["tools"].find { _1["kind"] == "vault" }
    assert_equal "Docs et fichiers", vault["default_name"]
    assert_equal "", vault["custom_name"]
    assert_equal @project.tools.find(vault["id"]).removable?, vault["removable"]
  end

  test "dates, pôle et veille de Nova : un champ date vidé efface la date" do
    pole = @hub.poles.create!(label: "Jardin", canonical_key: "garden", position: 0, enabled: true)
    write(:patch, "/projects/#{@project.id}", starts_on: "2026-03-01", ends_on: "2026-09-30", pole_id: pole.id, nova_watch: true)
    assert_response :success
    @project.reload
    assert_equal Date.new(2026, 3, 1), @project.starts_on
    assert_equal Date.new(2026, 9, 30), @project.ends_on
    assert_equal pole, @project.pole
    assert @project.nova_watch

    write(:patch, "/projects/#{@project.id}", ends_on: "", pole_id: nil)
    assert_response :success
    @project.reload
    assert_nil @project.ends_on
    assert_nil @project.pole_id
  end

  test "un Membre du projet ne change ni les dates ni les outils" do
    member = project("Haie", role: "member")
    write(:patch, "/projects/#{member.id}", starts_on: "2026-03-01")
    assert_response :forbidden
    write(:post, "/projects/#{member.id}/tools", kind: "external_link", url: "https://exemple.org")
    assert_response :forbidden
    assert_nil member.reload.starts_on
  end

  test "renommer, réordonner, ajouter puis retirer un lien externe" do
    messages = @project.tools.find_by!(kind: "message_board")
    docs = @project.tools.find_by!(kind: "vault")
    write(:patch, "/projects/#{@project.id}/tools/#{messages.id}", name: "Discussions")
    assert_response :success
    tools = read(@project)["project_settings"]["tools"]
    assert_equal "Discussions", tools.find { _1["id"] == messages.id }["name"]
    assert_equal "Discussions", tools.find { _1["id"] == messages.id }["custom_name"]

    write(:patch, "/projects/#{@project.id}/tools/#{messages.id}", name: "")
    assert_equal "", read(@project)["project_settings"]["tools"].find { _1["id"] == messages.id }["custom_name"]

    order = read(@project)["project_settings"]["tools"].map { _1["id"] }
    wanted = [ docs.id ] + (order - [ docs.id ])
    write(:patch, "/projects/#{@project.id}/tools/reorder", order: wanted.each_with_index.map { |id, i| { id: id, column: 0, position: i } })
    assert_response :no_content
    assert_equal wanted, read(@project)["project_settings"]["tools"].map { _1["id"] }

    write(:post, "/projects/#{@project.id}/tools", kind: "external_link")
    assert_response :unprocessable_content
    assert_equal "url_required", JSON.parse(response.body).dig("error", "code")

    write(:post, "/projects/#{@project.id}/tools", kind: "external_link", name: "Plan du site", url: "https://exemple.org/plan")
    assert_response :created
    link = read(@project)["project_settings"]["tools"].find { _1["kind"] == "external_link" }
    assert_equal "Plan du site", link["name"]
    assert_equal "https://exemple.org/plan", link["url"]
    assert link["removable"]

    write(:delete, "/projects/#{@project.id}/tools/#{link["id"]}")
    assert_response :no_content
    assert_nil read(@project)["project_settings"]["tools"].find { _1["kind"] == "external_link" }
  end

  test "la rétrospective s'ajoute depuis l'écran, une seule fois, puis sort des outils ajoutables" do
    write(:post, "/projects/#{@project.id}/tools", kind: "retrospective")
    assert_response :created
    r = read(@project)["project_settings"]
    assert_equal 1, r["tools"].count { _1["kind"] == "retrospective" }
    assert_not_includes r["addable"].map { _1["kind"] }, "retrospective"
  end

  test "un tableau de cartes et le reporting s'ajoutent une fois, puis sortent des outils ajoutables" do
    %w[card_table reporting].each do |kind|
      write(:post, "/projects/#{@project.id}/tools", kind: kind)
      assert_response :created
    end
    r = read(@project)["project_settings"]
    assert_equal 1, r["tools"].count { _1["kind"] == "card_table" }
    assert_equal 1, r["tools"].count { _1["kind"] == "reporting" }
    assert_not_includes r["addable"].map { _1["kind"] }, "card_table"
    assert_not_includes r["addable"].map { _1["kind"] }, "reporting"
  end

  test "une carte du Designer s'ajoute avec son adresse ; sans adresse ou avec une autre adresse : 422" do
    write(:post, "/projects/#{@project.id}/tools", kind: "designer_map")
    assert_response :unprocessable_content
    assert_equal "url_required", JSON.parse(response.body).dig("error", "code")

    write(:post, "/projects/#{@project.id}/tools", kind: "designer_map", url: "https://exemple.org/pas-une-carte")
    assert_response :unprocessable_content
    assert_equal 0, @project.tools.where(kind: "designer_map").count

    write(:post, "/projects/#{@project.id}/tools", kind: "designer_map", url: "https://designer.semisto.org/maps/42")
    assert_response :created
    # Plusieurs cartes sont normales : l'outil reste ajoutable.
    assert_includes read(@project)["project_settings"]["addable"].map { _1["kind"] }, "designer_map"
  end

  test "l'accueil dit si les réglages s'ouvrent" do
    get "/api/v1/my/projects/#{@project.id}/home"
    assert JSON.parse(response.body).dig("project_home", "project", "manage")
    member = project("Haie", role: "member")
    get "/api/v1/my/projects/#{member.id}/home"
    assert_not JSON.parse(response.body).dig("project_home", "project", "manage")
  end

  test "un projet d'un autre hub : 404 ; sans session : 401" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @other_one)
    memberships(:one_catalunya).delete
    read(elsewhere)
    assert_response :not_found
    sign_out
    read(@project)
    assert_response :unauthorized
  end

  # ── L'image du projet ──────────────────────────────────────────────────────

  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  def sending(bytes = PNG, name: "verger.png", type: "image/png", user: @me, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "l'image : posée par un envoi direct, lue dans les réglages, remplacée puis retirée" do
    assert_nil read(@project).dig("project_settings", "project", "image_url")

    write(:patch, "/projects/#{@project.id}", icon: sending)
    assert_response :success
    assert @project.reload.icon.attached?
    assert_match(%r{\A/}, read(@project).dig("project_settings", "project", "image_url"))

    former = @project.icon.blob_id
    write(:patch, "/projects/#{@project.id}", icon: sending(PNG, name: "autre.png"))
    assert_response :success
    assert_not_equal former, @project.reload.icon.blob_id

    write(:patch, "/projects/#{@project.id}", remove_icon: true)
    assert_response :success
    assert_not @project.reload.icon.attached?
    assert_nil read(@project).dig("project_settings", "project", "image_url")
  end

  test "l'image : un fichier qui n'est pas une image, ou un envoi qui n'est pas le mien, est refusé" do
    write(:patch, "/projects/#{@project.id}", icon: sending("du texte", name: "note.txt", type: "text/plain"))
    assert_response :unprocessable_content
    assert_not @project.reload.icon.attached?

    write(:patch, "/projects/#{@project.id}", icon: sending(PNG, user: @other_one))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
    assert_not @project.reload.icon.attached?
  end

  test "l'image : un Membre du projet ne la change pas" do
    member = project("Haie", role: "member")
    write(:patch, "/projects/#{member.id}", icon: sending)
    assert_response :forbidden
    assert_not member.reload.icon.attached?
  end

  # ── Les réglages d'une instance d'outil ────────────────────────────────────

  test "un outil : son nom, l'adresse et la phrase d'un lien externe se règlent, les cases du type se lisent" do
    messages = @project.tools.find_by!(kind: "message_board")
    write(:post, "/projects/#{@project.id}/tools", kind: "external_link", name: "Drive", url: "https://exemple.org/a")
    link = @project.tools.find_by!(kind: "external_link")

    tools = read(@project)["project_settings"]["tools"]
    render = tools.find { _1["id"] == link.id }
    assert_equal [ true, "" ], [ render["url_kind"], render["description"] ]
    assert_equal [ false, nil, [] ], tools.find { _1["id"] == messages.id }.values_at("url_kind", "description", "settings")

    write(:patch, "/projects/#{@project.id}/tools/#{link.id}", name: "Drive Semisto", url: "https://exemple.org/b", description: "Les devis 2026.")
    assert_response :success
    link.reload
    assert_equal [ "Drive Semisto", "https://exemple.org/b", "Les devis 2026." ], [ link.name, link.url, link.description ]
    assert_equal "Les devis 2026.", read(@project)["project_settings"]["tools"].find { _1["id"] == link.id }["description"]

    write(:patch, "/projects/#{@project.id}/tools/#{link.id}", url: "")
    assert_response :unprocessable_content
    assert_equal "https://exemple.org/b", link.reload.url
  end

  test "un outil vide se retire, un outil qui porte du travail se refuse sous un code nommé" do
    messages = @project.tools.find_by!(kind: "message_board")
    assert read(@project)["project_settings"]["tools"].find { _1["id"] == messages.id }["removable"]
    Current.set(user: @other_one, hub: @hub) do
      Recording.compose!(bucket: @project, creator: @other_one, parent: messages.root_recording, recordable: Message.new, title: "Point météo")
    end
    assert_not read(@project)["project_settings"]["tools"].find { _1["id"] == messages.id }["removable"]

    write(:delete, "/projects/#{@project.id}/tools/#{messages.id}")
    assert_response :unprocessable_content
    assert_equal "tool_not_empty", JSON.parse(response.body).dig("error", "code")
    assert @project.tools.exists?(messages.id)
  end

  def blob_png(name)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: name, content_type: "image/png")
  end

  def direct_upload(bytes: "carte du verger", user: @me)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "carte.txt", byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "une description à fichiers joints se reprend dans l'éditeur : fichier gardé, neuf pris, étranger retiré" do
    kept = blob_png("plan.png")
    foreign = blob_png("autre.png")
    @project.update!(description: %(<p>Le plan</p><action-text-attachment sgid="#{kept.attachable_sgid}"></action-text-attachment>))

    r = read(@project)["project_settings"]["project"]
    assert r["description_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(r["description_source_html"]).css("action-text-attachment[sgid]").size

    body = r["description_source_html"] +
            %(<action-text-attachment signed-id="#{direct_upload}"></action-text-attachment>) +
            %(<action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>)
    write(:patch, "/projects/#{@project.id}", description: body)
    assert_response :success
    assert_equal %w[plan.png carte.txt], @project.reload.description.body.attachments.map { _1.attachable.filename.to_s }

    write(:patch, "/projects/#{@project.id}", description: %(<p>Sans fichier</p>))
    assert_response :success
    assert_equal 0, @project.reload.description.body.attachments.size
  end

  test "une description : le fichier d'une autre personne est refusé en 422 sur le champ description" do
    write(:patch, "/projects/#{@project.id}", description: %(<p>x</p><action-text-attachment signed-id="#{direct_upload(user: @other_one)}"></action-text-attachment>))
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "invalid_signed_id", error["code"]
    assert_equal "description", error["field"]
  end

  def as_bearer(verb, path, params)
    token = ApiToken.create!(user: @me, hub: @hub, name: "admin", scopes: %w[projecto])
    sign_out
    send(verb, "/api/v1#{path}", params: params, as: :json, headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s })
  end

  test "PATCH /projects/{id} par jeton Bearer : un sgid étranger est retiré, un fichier réservé dans un autre hub est refusé" do
    foreign = blob_png("autre.png")
    as_bearer(:patch, "/projects/#{@project.id}", description: %(<p>x</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal 0, @project.reload.description.body.attachments.size

    other_hub = hubs(:catalunya)
    blob = ApiDirectUpload.reserve!(user: @me, hub: other_hub, filename: "ailleurs.txt", byte_size: 3,
                                    checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    blob.upload(StringIO.new("abc"))
    as_bearer(:patch, "/projects/#{@project.id}", description: %(<p>y</p><action-text-attachment signed-id="#{blob.signed_id}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "POST /projects : la description passe par la même porte, un sgid étranger est retiré" do
    foreign = blob_png("autre.png")
    write(:post, "/projects", name: "Neuf", kind: "circle", description: %(<p>Plan</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment><action-text-attachment signed-id="#{direct_upload}"></action-text-attachment>))
    assert_response :created
    new = Project.find(JSON.parse(response.body)["project"]["id"])
    assert_equal %w[carte.txt], new.description.body.attachments.map { _1.attachable.filename.to_s }
  end
end
