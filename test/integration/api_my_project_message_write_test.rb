require "test_helper"

# v2, écrire sur le tableau de messages d'un projet :
#   GET    /api/v1/my/projects/:project_id/messages/new     (le composeur)
#   POST   /api/v1/my/projects/:project_id/messages         (publier, brouillon, programmer)
#   PATCH  /api/v1/my/projects/:project_id/messages/:id     (modifier)
#   POST   /api/v1/my/projects/:project_id/messages/:id/pin (épingler ; DELETE désépingle)
# Ce que ce banc gèle :
# - le composeur dit le tableau, les catégories proposées, les abonnés que
#   « prévenir » touchera (sans moi) et les personnes à choisir ;
# - publier passe par `Message.post!` : catégorie, « qui est prévenu » ;
# - le brouillon et la publication programmée retiennent tableau et catégorie ;
# - modifier suit `Message#editable_by?` (auteur ou admin du hub), et la page
#   offre le corps à l'éditeur avec ses fichiers joints (gardés, neufs par
#   envoi direct, retirés), sans jamais attacher le fichier d'un autre ;
# - épingler plafonne à dix par tableau (422 pin_cap) ;
# - un lecteur (projet sur invitation dont je ne suis pas) est refusé en 403
#   read_only_project partout ; un tableau inconnu ou un hub étranger, 404.
class ApiMyProjectMessageWriteTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], createur: @autre)
    Current.set(user: createur, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: createur, access: "invite_only")
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @tableau = p.install_tool!(kind: "message_board", creator: createur).root_recording
      p
    end
  end

  def poster(projet, titre, corps: "<p>Rendez-vous samedi au verger.</p>", auteur: @autre)
    Current.set(user: auteur, hub: projet.hub) do
      Message.post!(@tableau, creator: auteur, title: titre, body: corps, notify: "none")
    end
  end

  def erreur = JSON.parse(response.body).dig("error", "code")

  def base(p) = "/api/v1/my/projects/#{p.id}/messages"

  test "le composeur : tableau, catégories, abonnés sans moi, personnes à choisir" do
    p = projet("Verger", membres: [ @moi ])
    get "#{base(p)}/new"
    assert_response :success
    c = JSON.parse(response.body)["message_composer"]
    assert_equal({ "id" => @tableau.id, "title" => @tableau.title }, c["board"])
    assert_equal MessageCategory.where(bucket: p).ordered.map(&:id), c["categories"].map { _1["id"] }
    assert(c["categories"].none? { _1["news"] })
    assert_equal [ @autre.id ], c["subscribers"].map { _1["id"] }
    assert_not_includes c["people"].map { _1["id"] }, @moi.id
    assert_includes c["people"].map { _1["id"] }, @autre.id

    get "#{base(p)}/new", params: { board_id: 0 }
    assert_response :not_found
  end

  test "publier : catégorie posée, seules les personnes choisies sont prévenues" do
    p = projet("Verger")
    MessageCategory.seed_defaults!(p)
    categorie = MessageCategory.where(bucket: p).ordered.second
    assert_difference -> { Notification.where(kind: "message").count }, 1 do
      post base(p), params: { title: "Taille d'hiver", body: "<p>Samedi, <strong>9 h</strong>.</p>", category_id: categorie.id,
                              notify: "selected", notify_user_ids: [ @autre.id ] }, headers: ORIGINE, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("message", "id"))
    assert_equal "Taille d'hiver", r.title
    assert_equal @tableau.id, r.parent_id
    assert_equal categorie, r.recordable.message_category
    assert_includes r.recordable.body.to_s, "<strong>9 h</strong>"
    assert_equal @autre, Notification.where(kind: "message").last.recipient
    assert r.subscribed?(@moi)

    post base(p), params: { title: " ", body: "<p>Sans titre</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "title_required", erreur
  end

  test "enregistrer le brouillon et programmer : le tableau et la catégorie sont retenus" do
    p = projet("Verger")
    MessageCategory.seed_defaults!(p)
    categorie = MessageCategory.where(bucket: p).ordered.first
    assert_difference -> { @moi.drafts.count }, 1 do
      post base(p), params: { commit_action: "draft", title: "À relire", body: "<p>Premier jet</p>", category_id: categorie.id, notify: "none" },
                    headers: ORIGINE, as: :json
    end
    assert_response :created
    d = @moi.drafts.order(:id).last
    assert_equal [ "message", @tableau.id, categorie.id, "none", nil ], [ d.kind, d.message_board_recording_id, d.message_category_id, d.notify_mode, d.publish_at ]

    post base(p), params: { commit_action: "draft", title: "Vide", body: "<p> </p>" }, headers: ORIGINE, as: :json
    assert_equal "body_required", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "publish_at_required", erreur

    assert_no_difference -> { @moi.drafts.count } do
      post base(p), params: { commit_action: "schedule", title: "Trop tard", body: "<p>Hier</p>", publish_at: 1.hour.ago.in_time_zone(@hub.timezone).strftime("%Y-%m-%dT%H:%M") },
                    headers: ORIGINE, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "publish_at_past", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>", publish_at: "2030-01-15T09:30" },
                  headers: ORIGINE, as: :json
    assert_response :created
    d = @moi.drafts.order(:id).last
    assert_equal Time.find_zone(@hub.timezone).parse("2030-01-15 09:30"), d.publish_at
    assert_equal @tableau.id, d.message_board_recording_id
    assert_equal 0, Recording.where(bucket: p, recordable_type: "Message").count
  end

  test "modifier : l'auteur corrige titre, corps et catégorie ; un autre membre est refusé" do
    p = projet("Verger")
    m = poster(p, "Coquille", auteur: @moi)
    page = JSON.parse((get("#{base(p)}/#{m.id}") && response.body))["project_message"]
    assert page.dig("edit", "body_editable")
    assert_includes page.dig("edit", "body_source_html"), "Rendez-vous samedi"
    categorie = MessageCategory.where(bucket: p).ordered.first
    assert_includes page.dig("edit", "categories").map { _1["id"] }, categorie.id

    patch "#{base(p)}/#{m.id}", params: { title: "Corrigé", body: "<p>Dimanche plutôt.</p>", category_id: categorie.id },
                                headers: ORIGINE, as: :json
    assert_response :success
    corps = JSON.parse(response.body)["project_message"]
    assert_equal "Corrigé", corps.dig("message", "title")
    assert_equal categorie.id, corps.dig("message", "category", "id")
    assert_includes corps.dig("message", "body_html"), "Dimanche plutôt."

    patch "#{base(p)}/#{m.id}", params: { category_id: "" }, headers: ORIGINE, as: :json
    assert_nil m.recordable.reload.message_category

    patch "#{base(p)}/#{m.id}", params: { title: "" }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur

    autre = poster(p, "Pas à moi")
    assert_nil JSON.parse((get("#{base(p)}/#{autre.id}") && response.body)).dig("project_message", "edit")
    patch "#{base(p)}/#{autre.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "not_editable", erreur
    assert_equal "Pas à moi", autre.reload.title
  end

  def envoi(user: @moi, hub: @hub, nom: "carte.txt", octets: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  def pieces(m) = m.recordable.reload.body.body.attachments.map { _1.attachable.filename.to_s }

  test "un admin du hub modifie le message d'un autre ; les fichiers joints se gardent, s'ajoutent et se retirent" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    m = poster(p, "Le plan", corps: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    get "#{base(p)}/#{m.id}"
    edit = JSON.parse(response.body).dig("project_message", "edit")
    assert edit["body_editable"], "un fichier joint se reprend dans l'éditeur"
    source = Nokogiri::HTML5.fragment(edit["body_source_html"])
    assert_equal 1, source.css("action-text-attachment[sgid]").size
    assert_equal "plan.png", source.at_css("action-text-attachment")["filename"]
    assert_nil source.at_css("action-text-attachment")["content"]

    # Le titre seul ne touche pas au corps.
    patch "#{base(p)}/#{m.id}", params: { title: "Le plan du verger" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal [ "plan.png" ], pieces(m)

    # Le corps renvoyé tel que l'éditeur l'a repris garde la pièce, et en prend une neuve.
    patch "#{base(p)}/#{m.id}", params: { body: edit["body_source_html"] + %(<action-text-attachment signed-id="#{envoi}" filename="carte.txt"></action-text-attachment>) },
                                headers: ORIGINE, as: :json
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(m)

    # Un corps sans la pièce la retire.
    patch "#{base(p)}/#{m.id}", params: { body: "<p>Sans le plan</p>" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal [], pieces(m)
  end

  test "un fichier qui n'est pas à moi, ou d'un autre hub, ou un sgid étranger au corps, ne s'attache pas" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Le plan")

    patch "#{base(p)}/#{m.id}", params: { body: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: @autre)}"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur

    patch "#{base(p)}/#{m.id}", params: { body: %(<p>x</p><action-text-attachment signed-id="#{envoi(hub: hubs(:catalunya))}"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur

    # Un fichier réservé mais jamais envoyé.
    vide = ApiDirectUpload.reserve!(user: @moi, hub: @hub, filename: "x.txt", byte_size: 3, checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    patch "#{base(p)}/#{m.id}", params: { body: %(<p>x</p><action-text-attachment signed-id="#{vide.signed_id}"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "upload_incomplete", erreur

    # Le sgid d'un fichier qui n'est pas dans CE corps est écarté sans bruit.
    etranger = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    patch "#{base(p)}/#{m.id}", params: { body: %(<p>ok</p><action-text-attachment sgid="#{etranger.attachable_sgid}"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal [], pieces(m)
    assert_includes m.recordable.reload.body.to_s, "ok"
  end

  test "le filtre des pièces ne se contourne pas : figure Trix, balise en majuscules, url javascript" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Le plan")
    etranger = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    sgid = etranger.attachable_sgid
    contournements = {
      "figure data-trix-attachment" => %(<p>a</p><figure data-trix-attachment='{"sgid":"#{sgid}","contentType":"image/png"}'></figure>),
      "balise en majuscules" => %(<p>b</p><ACTION-TEXT-ATTACHMENT sgid="#{sgid}"></ACTION-TEXT-ATTACHMENT>),
      "url javascript" => %(<p>c</p><action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>)
    }
    contournements.each do |cas, corps|
      patch "#{base(p)}/#{m.id}", params: { body: corps }, headers: ORIGINE, as: :json
      assert_response :success, cas
      assert_equal 0, m.reload.recordable.body.body.attachments.size, "#{cas} : aucune pièce attachée"
      assert_not_includes m.recordable.body.to_s, "secret.png", cas
    end
  end

  test "un sgid gardé ne conserve que sgid, légende et présentation" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    m = poster(p, "Le plan", corps: %(<action-text-attachment sgid="#{blob.attachable_sgid}" caption="Le plan"></action-text-attachment>))
    get "#{base(p)}/#{m.id}"
    source = JSON.parse(response.body).dig("project_message", "edit", "body_source_html")
    assert_equal "Le plan", Nokogiri::HTML5.fragment(source).at_css("action-text-attachment")["caption"]
    patch "#{base(p)}/#{m.id}", params: { body: %(<action-text-attachment sgid="#{blob.attachable_sgid}" caption="Le plan" url="javascript:alert(1)" content="&lt;b&gt;x&lt;/b&gt;"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :success
    piece = m.recordable.reload.body.body.attachments.first
    assert_equal "plan.png", piece.attachable.filename.to_s
    assert_equal "Le plan", piece.node["caption"]
    assert_nil piece.node["url"]
    assert_nil piece.node["content"]
  end

  FILET = %(<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>)

  test "un contenu de l'éditeur v1 (filet) se reprend dans l'éditeur et ressort intact après la correction d'un mot" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Filet")
    # Un corps déjà stocké (écrit avant le tri des pièces) : posé sans valider.
    ActionText::RichText.where(record: m.recordable).update_all(body: "<p>Avant</p>#{FILET}")
    get "#{base(p)}/#{m.id}"
    edit = JSON.parse(response.body).dig("project_message", "edit")
    assert edit["body_editable"]
    source = Nokogiri::HTML5.fragment(edit["body_source_html"]).at_css("action-text-attachment")
    assert_equal "application/vnd.actiontext.horizontal-divider", source["content-type"]
    assert_equal "<hr>", source["content"]

    patch "#{base(p)}/#{m.id}", params: { body: edit["body_source_html"].sub("Avant", "Après") }, headers: ORIGINE, as: :json
    assert_response :success
    corps = m.recordable.reload.body.body
    assert_includes corps.to_html, "Après"
    assert_equal 1, corps.attachments.size
    assert_equal "application/vnd.actiontext.horizontal-divider", corps.attachments.first.node["content-type"]
  end

  test "un contenu sans sgid inventé par l'appelant n'est jamais gardé, seul celui que le corps portait déjà l'est" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Sans filet")
    patch "#{base(p)}/#{m.id}", params: { body: "<p>Texte</p>#{FILET}" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal 0, m.recordable.reload.body.body.attachments.size
  end

  test "un sgid d'un fichier d'un autre hub, glissé dans un corps, ne s'attache jamais" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Sans intrus")
    etranger = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    patch "#{base(p)}/#{m.id}", params: { body: %(<p>ok</p><action-text-attachment sgid="#{etranger.attachable_sgid}"></action-text-attachment>) }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal [], pieces(m)
  end

  test "un corps avec une vidéo brute s'édite : la vidéo ressort intacte, une balise brute du client est retirée" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    m = poster(p, "Vidéo")
    ActionText::RichText.where(record: m.recordable).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    get "#{base(p)}/#{m.id}"
    edit = JSON.parse(response.body).dig("project_message", "edit")
    assert_equal true, edit["body_editable"]
    assert_includes edit["body_source_html"], "<bloc-garde"
    assert_not_includes edit["body_source_html"], "<video"
    patch "#{base(p)}/#{m.id}", params: { body: edit["body_source_html"].sub("Avant", "Après") }, headers: ORIGINE, as: :json
    assert_response :success
    assert_includes m.recordable.reload.body.body.to_html, "Après"
    assert_includes m.recordable.body.body.to_html, %(<video src="https://exemple.org/v.mp4"></video>)
    patch "#{base(p)}/#{m.id}", params: { body: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) }, headers: ORIGINE, as: :json
    assert_response :success
    assert_no_match(/<iframe|<video/, m.recordable.reload.body.body.to_html)
  end

  test "un corps dont une pièce serait supprimée à l'enregistrement reste en lecture : 422 body_not_editable" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    {
      "filet text/html" => %(<p>Avant</p><action-text-attachment content-type="text/html" content="&lt;hr&gt;"></action-text-attachment>),
      "image distante sans type image" => %(<p>Avant</p><action-text-attachment url="https://exemple.org/pomme.png" content-type="image"></action-text-attachment>),
      "image distante sans type" => %(<p>Avant</p><action-text-attachment url="https://exemple.org/pomme.png"></action-text-attachment>),
      "img relative" => %(<p>Avant</p><img src="pomme.png">)
    }.each do |cas, html|
      m = poster(p, "Pièce #{cas}")
      ActionText::RichText.where(record: m.recordable).update_all(body: html)
      get "#{base(p)}/#{m.id}"
      assert_equal false, JSON.parse(response.body).dig("project_message", "edit", "body_editable"), cas
      patch "#{base(p)}/#{m.id}", params: { body: "<p>Écrasé</p>" }, headers: ORIGINE, as: :json
      assert_response :unprocessable_content, cas
      assert_equal "body_not_editable", erreur, cas
    end
  end

  test "épingler et désépingler, dix au plus par tableau" do
    p = projet("Verger")
    messages = 11.times.map { poster(p, "Message #{_1}") }
    messages.first(10).each do |m|
      post "#{base(p)}/#{m.id}/pin", headers: ORIGINE
      assert_response :no_content
    end
    assert messages.first.recordable.reload.pinned?
    post "#{base(p)}/#{messages.last.id}/pin", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "pin_cap", erreur
    assert_not messages.last.recordable.reload.pinned?

    delete "#{base(p)}/#{messages.first.id}/pin", headers: ORIGINE
    assert_response :no_content
    assert_not messages.first.recordable.reload.pinned?
  end

  test "archiver et mettre à la corbeille passent par la spine, avec le hub du projet" do
    p = projet("Verger")
    a = poster(p, "À ranger")
    t = poster(p, "À jeter")
    entetes = ORIGINE.merge("X-Hub-Id" => p.hub_id.to_s)
    post "/api/v1/recordings/#{a.id}/archive", headers: entetes
    assert_response :success
    assert_equal "archived", a.reload.status
    delete "/api/v1/recordings/#{t.id}", headers: entetes
    assert_response :success
    assert_equal "trashed", t.reload.status
    get "#{base(p)}/#{t.id}"
    assert_response :not_found
  end

  test "un lecteur ne compose, ne publie, n'épingle ni ne modifie : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    m = poster(p, "Compte rendu")
    get "#{base(p)}/new"
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    post base(p), params: { title: "Intrus", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    post base(p), params: { commit_action: "draft", title: "Intrus", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    post "#{base(p)}/#{m.id}/pin", headers: ORIGINE
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_not m.recordable.reload.pinned?
    assert_equal 0, @moi.drafts.count
  end

  test "un projet d'un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    ailleurs = hubs(:catalunya)
    p = Current.set(user: @autre, hub: ailleurs) do
      Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @autre, access: "all_access")
    end
    memberships(:one_catalunya).delete
    get "#{base(p)}/new"
    assert_response :not_found
    post base(p), params: { title: "x", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_response :not_found

    reset!
    get "#{base(p)}/new"
    assert_response :unauthorized
  end

  # ── La note vocale du corps (v1 `shared/_voice_recorder`) ────────────────────

  def note_vocale(nom = "voice-note.webm", octets: "OggS audio", type: "audio/webm", user: @moi, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "publier avec une note vocale : elle s'attache, la page la rend, la correction la remplace puis la retire" do
    p = projet("Verger")
    post base(p), params: { title: "Parlé", body: "<p>Écoute.</p>", notify: "none", voice_note: note_vocale }, headers: ORIGINE, as: :json
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("message", "id"))
    assert r.recordable.voice_note.attached?
    get "#{base(p)}/#{r.id}"
    assert_not_nil JSON.parse(response.body).dig("project_message", "message", "note_vocale")

    ancienne = r.recordable.voice_note.blob.id
    patch "#{base(p)}/#{r.id}", params: { voice_note: note_vocale("autre.webm", octets: "OggS autre") }, headers: ORIGINE, as: :json
    assert_response :success
    assert_not_equal ancienne, r.recordable.reload.voice_note.blob.id, "une nouvelle note remplace l'ancienne"

    patch "#{base(p)}/#{r.id}", params: { title: "Parlé encore" }, headers: ORIGINE, as: :json
    assert r.recordable.reload.voice_note.attached?, "sans clé de note, elle ne bouge pas"

    blob_retire = r.recordable.reload.voice_note.blob
    # Retirer la note se fait dans la transaction de la correction : le blob se purge APRÈS elle
    # (`purge_later`), pas dedans (une transaction annulée ne détruirait pas un fichier).
    assert_enqueued_with(job: ActiveStorage::PurgeJob) do
      patch "#{base(p)}/#{r.id}", params: { remove_voice_note: true }, headers: ORIGINE, as: :json
    end
    assert_response :success
    assert_not r.recordable.reload.voice_note.attached?
    assert ActiveStorage::Blob.exists?(blob_retire.id), "le fichier n'est pas détruit dans la transaction : la file s'en charge"
    assert_nil JSON.parse(response.body).dig("project_message", "message", "note_vocale")
  end

  test "une note vocale refusée ne publie rien : pas un son, trop grosse, celle d'un autre, brouillon" do
    p = projet("Verger")
    {
      note_vocale("plan.txt", octets: "Le plan de plantation.", type: "text/plain") => "invalid_voice_note",
      note_vocale(user: @autre) => "invalid_signed_id",
      note_vocale(hub: hubs(:catalunya)) => "invalid_signed_id",
      "n-importe-quoi" => "invalid_signed_id"
    }.each do |signed_id, code|
      assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
        post base(p), params: { title: "Refusé", body: "<p>x</p>", voice_note: signed_id }, headers: ORIGINE, as: :json
      end
      assert_response :unprocessable_content
      assert_equal code, erreur
      assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")
    end

    gros = note_vocale
    ActiveStorage::Blob.find_signed(gros).update_columns(byte_size: 26.megabytes)
    post base(p), params: { title: "Trop gros", body: "<p>x</p>", voice_note: gros }, headers: ORIGINE, as: :json
    assert_equal "voice_note_too_large", erreur

    %w[draft schedule].each do |action|
      assert_no_difference [ -> { Draft.count }, -> { Recording.where(recordable_type: "Message").count } ] do
        post base(p), params: { commit_action: action, title: "Brouillon", body: "<p>x</p>", publish_at: 2.days.from_now.iso8601, voice_note: note_vocale },
                      headers: ORIGINE, as: :json
      end
      assert_equal "voice_note_publish_only", erreur
    end
  end

  test "des octets de PDF annoncés audio/webm et nommés .webm : refusés par le contenu, à la publication comme à la correction, sans rien écrire" do
    p = projet("Verger")
    pdf = "%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n"
    faux = -> { note_vocale("voice-note.webm", octets: pdf, type: "audio/webm") }

    assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
      post base(p), params: { title: "Faux son", body: "<p>x</p>", notify: "none", voice_note: faux.call }, headers: ORIGINE, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "invalid_voice_note", erreur
    assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")

    post base(p), params: { title: "Vrai message", body: "<p>Avant.</p>", notify: "none" }, headers: ORIGINE, as: :json
    assert_response :created
    m = Recording.find(JSON.parse(response.body).dig("message", "id"))
    assert_no_difference -> { Recording.count } do
      patch "#{base(p)}/#{m.id}", params: { body: "<p>Après.</p>", voice_note: faux.call }, headers: ORIGINE, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "invalid_voice_note", erreur
    assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")
    assert_includes m.recordable.reload.body.to_s, "Avant."
    assert_not_includes m.recordable.body.to_s, "Après."
    assert_not m.recordable.voice_note.attached?
  end

  test "la note vocale d'un message se corrige comme le texte : un autre membre que l'auteur est refusé" do
    p = projet("Verger")
    m = poster(p, "Sujet")
    patch "#{base(p)}/#{m.id}", params: { voice_note: note_vocale }, headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "not_editable", erreur
    assert_not m.recordable.reload.voice_note.attached?
  end
end
