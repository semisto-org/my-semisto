require "test_helper"

# v2, les liens cloud d'un coffre « Docs & fichiers » :
#   GET   /api/v1/my/projects/:project_id/cloud_links/new   (le formulaire)
#   POST  /api/v1/my/projects/:project_id/cloud_links       (ajouter)
#   GET   /api/v1/my/projects/:project_id/cloud_links/:id   (la page)
#   PATCH /api/v1/my/projects/:project_id/cloud_links/:id   (modifier)
# Ce que ce banc gèle :
# - ajouter passe par `CloudLink.post!` (qui est prévenu compris) ; une adresse
#   manquante ou qui n'est pas web est refusée sous un code nommé ;
# - modifier passe par `CloudLink#revise!` ; les clés absentes gardent leur
#   valeur ; un titre vidé retombe sur l'adresse ;
# - un lien doit vivre sous un coffre visible du projet, hors corbeille ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectCloudLinksTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def project(name, members: [ @me ], hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
  end

  def folder(project, title, parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Vault.new, title: title)
    end
  end

  def link(project, url, parent: @vault, title: nil, notes: nil)
    Current.set(user: @other_one, hub: project.hub) do
      CloudLink.post!(parent, creator: @other_one, url: url, service: nil, notes: notes, title: title, notify: "none")
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/cloud_links"
  def error = JSON.parse(response.body).dig("error", "code")

  def read(p, l)
    get "#{base(p)}/#{l.id}"
    assert_response :success
    JSON.parse(response.body)["project_cloud_link"]
  end

  test "le formulaire : le dossier, qui prévenir, les services de la v1" do
    p = project("Verger")
    plans = folder(p, "Plans")
    get "#{base(p)}/new", params: { vault_id: plans.id }
    assert_response :success
    c = JSON.parse(response.body)["cloud_link_composer"]
    assert_equal({ "id" => plans.id, "title" => "Plans" }, c["vault"])
    assert_includes c["services"], { "key" => "google_drive", "label" => "Google Drive" }
    assert_includes c["services"], { "key" => "other", "label" => "Autre service" }
  end

  test "ajouter : dans le dossier, l'adresse normalisée, le titre par défaut, qui est prévenu" do
    p = project("Verger")
    plans = folder(p, "Plans")
    assert_difference -> { Recording.where(recordable_type: "CloudLink").count }, 1 do
      post base(p), params: { vault_id: plans.id, url: "drive.google.com/file/d/abc", title: " ", notes: "<p>Le relevé</p>",
                              notify: "none" }, headers: ORIGIN, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("cloud_link", "id"))
    assert_equal [ plans.id, "https://drive.google.com/file/d/abc", "https://drive.google.com/file/d/abc" ], [ r.parent_id, r.recordable.url, r.title ]
    assert_includes r.recordable.notes.to_s, "Le relevé"
    page = read(p, r)
    assert_equal [ "google_drive", "Google Drive", "https://drive.google.com/file/d/abc" ],
                 page["link"].values_at("effective_service", "service_label", "url_sure")
    assert page.dig("edit", "notes_editable")
  end

  test "une adresse javascript: déjà en base ne devient pas une adresse sûre (la page n'en fait pas un lien)" do
    p = project("Verger")
    l = link(p, "https://drive.google.com/file/d/abc")
    l.recordable.update_columns(url: "javascript:alert(document.cookie)")
    page = read(p, l)
    assert_equal "javascript:alert(document.cookie)", page.dig("link", "url")
    assert_nil page.dig("link", "url_sure")
  end

  # Le fil d'un lien cloud (commentaires, références, abonnés) est celui de la spine : la page
  # React `LienCloud` le lit ici, la v1 y redirige (`ReactRedirect`).
  test "la page d'un lien commenté et cité ailleurs rend ses commentaires et ses références" do
    p = project("Verger")
    l = link(p, "https://drive.google.com/file/d/abc", title: "Relevé")
    closed = project("Cercle fermé", members: [])
    table = Current.set(user: @other_one, hub: @hub) { p.install_tool!(kind: "message_board", creator: @other_one).root_recording }
    cite = %(<p>Voir <a href="/cloud_links/#{l.id}">le relevé</a></p>)
    visible = Current.set(user: @other_one, hub: @hub) { Message.post!(table, creator: @other_one, title: "Récap", body: cite, notify: "none") }
    closed_table = Current.set(user: @other_one, hub: @hub) { closed.install_tool!(kind: "message_board", creator: @other_one).root_recording }
    secret = Current.set(user: @other_one, hub: @hub) { Message.post!(closed_table, creator: @other_one, title: "Confidentiel", body: cite, notify: "none") }
    [ visible, secret ].each(&:sync_references!)
    Current.set(user: @other_one, hub: @hub) { l.comment!(creator: @other_one, summon: false, body: "<p>Bien reçu.</p>") }

    page = read(p, l)
    assert_equal 1, page["comments"].size
    assert_includes page["comments"].first["body_html"], "Bien reçu."
    assert_equal [ visible.id ], page["references"].map { _1["id"] }
    assert_equal "Récap", page["references"].first["title"]
    assert_not_includes page.to_json, "Confidentiel"
    assert_not_includes page.to_json, "Cercle fermé"
    assert_kind_of Array, page["subscribers"]
  end

  test "ajouter : une adresse manquante, qui n'est pas web, ou un service inconnu est refusé" do
    p = project("Verger")
    assert_no_difference -> { Recording.where(recordable_type: "CloudLink").count } do
      post base(p), params: { url: "" }, headers: ORIGIN, as: :json
      assert_equal "url_required", error
      post base(p), params: { url: "ftp://exemple.org/plan" }, headers: ORIGIN, as: :json
      assert_equal "url_invalid", error
      post base(p), params: { url: "https://exemple.org", service: "myspace" }, headers: ORIGIN, as: :json
      assert_equal [ "invalid", "service" ], [ error, JSON.parse(response.body).dig("error", "field") ]
    end
  end

  test "modifier : les clés absentes gardent leur valeur ; un titre vidé retombe sur l'adresse" do
    p = project("Verger")
    l = link(p, "https://exemple.org/plan", title: "Plan", notes: "<p>Relevé</p>")
    patch "#{base(p)}/#{l.id}", params: { service: "nextcloud" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ "Plan", "https://exemple.org/plan", "nextcloud" ], [ l.reload.title, l.recordable.url, l.recordable.service ]
    assert_includes l.recordable.notes.to_s, "Relevé"

    patch "#{base(p)}/#{l.id}", params: { url: "https://exemple.org/v2", title: "", notes: "" }, headers: ORIGIN, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_cloud_link"]
    assert_equal [ "https://exemple.org/v2", "https://exemple.org/v2" ], page["link"].values_at("title", "url")
    assert_nil page.dig("link", "notes_html")

    patch "#{base(p)}/#{l.id}", params: { url: "pas une adresse" }, headers: ORIGIN, as: :json
    assert_equal "url_invalid", error
    assert_equal "https://exemple.org/v2", l.recordable.reload.url
  end

  test "hors d'un coffre visible ou à la corbeille : 404" do
    p = project("Verger")
    discarded = link(p, "https://exemple.org/jete")
    Current.set(user: @other_one, hub: @hub) { discarded.trash! }
    get "#{base(p)}/#{discarded.id}"
    assert_response :not_found

    other = project("Ailleurs")
    l = link(other, "https://exemple.org/ailleurs")
    get "#{base(p)}/#{l.id}"
    assert_response :not_found
    patch "#{base(p)}/#{l.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "un lecteur lit, mais n'ajoute ni ne modifie : 403 read_only_project" do
    p = project("Standard fermé", members: [])
    l = link(p, "https://exemple.org/plan", title: "Plan")
    page = read(p, l)
    assert_not page.dig("project", "writable")
    assert_nil page["edit"]
    get "#{base(p)}/new"
    assert_equal "read_only_project", error
    post base(p), params: { url: "https://exemple.org/x" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", error
    patch "#{base(p)}/#{l.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", error
    assert_equal "Plan", l.reload.title
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    p = project("Secret", hub: hubs(:catalunya), members: [])
    l = link(p, "https://exemple.org/confidentiel", title: "confidentiel")
    memberships(:one_catalunya).delete
    get "#{base(p)}/#{l.id}"
    assert_response :not_found
    assert_not_includes response.body, "confidentiel"

    reset!
    get "#{base(p)}/#{l.id}"
    assert_response :unauthorized
  end

  def sending(user: @me, hub: @hub, bytes: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: "carte.txt", byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "les notes d'un lien gardent leurs fichiers joints, en prennent de neufs et les retirent" do
    p = project("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    l = link(p, "https://exemple.org/plan", notes: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    edit = read(p, l)["edit"]
    assert edit["notes_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(edit["notes_source_html"]).css("action-text-attachment[sgid][filename='plan.png']").size

    patch "#{base(p)}/#{l.id}", params: { title: "Plan du verger" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 1, l.recordable.reload.notes.body.attachments.size

    patch "#{base(p)}/#{l.id}", params: { notes: edit["notes_source_html"] + %(<action-text-attachment signed-id="#{sending}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal %w[plan.png carte.txt], l.recordable.reload.notes.body.attachments.map { _1.attachable.filename.to_s }

    patch "#{base(p)}/#{l.id}", params: { notes: "<p>Sans pièce</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 0, l.recordable.reload.notes.body.attachments.size

    patch "#{base(p)}/#{l.id}", params: { notes: %(<action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", error
  end

  test "le filtre des pièces des notes ne se contourne pas : sgid d'ailleurs, figure Trix, url javascript" do
    p = project("Verger")
    l = link(p, "https://exemple.org/plan")
    foreign = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    sgid = foreign.attachable_sgid
    {
      "sgid d'ailleurs" => %(<p>a</p><action-text-attachment sgid="#{sgid}"></action-text-attachment>),
      "figure data-trix-attachment" => %(<p>b</p><figure data-trix-attachment='{"sgid":"#{sgid}","contentType":"image/png"}'></figure>),
      "url javascript" => %(<p>c</p><action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>)
    }.each do |item, body|
      patch "#{base(p)}/#{l.id}", params: { notes: body }, headers: ORIGIN, as: :json
      assert_response :success, item
      assert_equal 0, l.reload.recordable.notes.body.attachments.size, "#{item} : aucune pièce attachée"
      assert_not_includes l.recordable.notes.to_s, "secret.png", item
    end
  end

  test "titre seul : mention et image distante conservées, les notes ne sont pas réécrites" do
    p = project("Verger")
    l = link(p, "https://exemple.org/plan", notes: "<p>Avant</p>")
    raw = %(<p>Merci </p><action-text-attachment content-type="application/vnd.actiontext.mention" content="&lt;span&gt;@Julie&lt;/span&gt;"></action-text-attachment><action-text-attachment url="https://exemple.org/photo.png" content-type="image/png"></action-text-attachment>)
    ActionText::RichText.where(record: l.recordable).update_all(body: raw)
    before = l.recordable.reload.notes.body.to_html
    assert_includes before, "photo.png"
    patch "#{base(p)}/#{l.id}", params: { title: "Plan du verger" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Plan du verger", l.reload.title
    assert_equal before, l.recordable.reload.notes.body.to_html
  end

  test "ajouter : un sgid d'un autre corps n'est pas attaché aux notes du nouveau lien" do
    p = project("Verger")
    foreign = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    post base(p), params: { vault_id: @vault.id, url: "https://exemple.org/plan", notify: "none",
                            notes: %(<p>a</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("cloud_link", "id"))
    assert_equal 0, r.recordable.notes.body.attachments.size
    assert_not_includes r.recordable.notes.to_s, "secret.png"
    post base(p), params: { vault_id: @vault.id, url: "https://exemple.org/plan", notify: "none",
                            notes: %(<action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", error
  end

  test "des notes à pièce non-fichier (filet) se reprennent et ressortent intactes" do
    p = project("Verger")
    l = link(p, "https://exemple.org/plan", notes: "<p>Avant</p>")
    ActionText::RichText.where(record: l.recordable).update_all(
      body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>)
    )
    edit = read(p, l)["edit"]
    assert edit["notes_editable"]
    assert_includes edit["notes_source_html"], "horizontal-divider"
    patch "#{base(p)}/#{l.id}", params: { notes: edit["notes_source_html"].sub("Avant", "Après") }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 1, l.recordable.reload.notes.body.attachments.size
  end

  test "des notes avec une vidéo brute s'éditent : la vidéo ressort intacte, une balise brute du client est retirée" do
    p = project("Verger")
    l = link(p, "https://exemple.org/plan", notes: "<p>Avant</p>")
    ActionText::RichText.where(record: l.recordable).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    edit = read(p, l)["edit"]
    assert_equal true, edit["notes_editable"]
    assert_includes edit["notes_source_html"], "<bloc-garde"
    assert_not_includes edit["notes_source_html"], "<video"
    patch "#{base(p)}/#{l.id}", params: { notes: edit["notes_source_html"].sub("Avant", "Après") }, headers: ORIGIN, as: :json
    assert_response :success
    assert_includes l.recordable.reload.notes.body.to_html, "Après"
    assert_includes l.recordable.notes.body.to_html, %(<video src="https://exemple.org/v.mp4"></video>)
    patch "#{base(p)}/#{l.id}", params: { notes: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_no_match(/<iframe|<video/, l.recordable.reload.notes.body.to_html)
  end
end
