require "test_helper"

# v2 : « Mes brouillons » (GET /api/v1/my/drafts) et la reprise d'un brouillon
# dans le composeur React de son genre (`draft_id`, `DraftResumption`).
# Ce que ce banc gèle :
# - la liste : mes brouillons de tous mes hubs, le plus récent d'abord, jamais
#   ceux d'un autre ; chacun dit où le reprendre (composeur v2 quand sa
#   destination est dans un projet que la v2 ouvre, éditeur v1 sinon) ;
# - le composeur rouvre MON brouillon de CE tableau ou de CE dossier, 404 sinon ;
# - enregistrer met à jour le même brouillon (choix rejoués), programmer pose sa
#   date, publier passe par `Draft#publish!` et le brouillon disparaît.
class ApiMyDraftsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @project = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @table = p.install_tool!(kind: "message_board", creator: @other_one).root_recording
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
    sign_in_as @me
  end

  def draft_invoice(kind: "message", destination: @table, user: @me, title: "Compte rendu", **attrs)
    Draft.compose!(user: user, hub: @hub, kind: kind, destination: destination, title: title, body: "<p>Le verger avance.</p>", **attrs)
  end

  def body = JSON.parse(response.body)
  def write(path, params) = post("/api/v1#{path}", params: params, headers: ORIGIN, as: :json)

  test "la liste : les miens, tous hubs, avec où les reprendre" do
    message = draft_invoice
    document = draft_invoice(kind: "document", destination: @vault, title: "Plan")
    without_destination = @me.drafts.create!(hub: @hub, kind: "message", title: "Ancien", body: "x")
    draft_invoice(user: @other_one, title: "Pas à moi")

    get "/api/v1/my/drafts"
    assert_response :success
    rows = body.dig("my_drafts", "drafts").index_by { _1["id"] }
    assert_equal [ message.id, document.id, without_destination.id ].sort, rows.keys.sort
    assert_equal "/projects/#{@project.id}/messages/new?board=#{@table.id}&draft=#{message.id}", rows[message.id]["url"]
    assert_equal "/projects/#{@project.id}/documents/new?folder=#{@vault.id}&draft=#{document.id}", rows[document.id]["url"]
    assert_equal({ "project_id" => @project.id, "project" => "Verger", "place" => @table.title }, rows[message.id]["destination"])
    # Sans destination : sa page React (« Nouveau brouillon »), pas l'éditeur v1.
    # Elle dit son hub : une personne de plusieurs hubs n'a pas de hub par défaut pour lui.
    assert_equal [ true, "/drafts/#{without_destination.id}?hub=#{@hub.id}" ], rows[without_destination.id].values_at("v2", "url")
    assert_nil rows[without_destination.id]["destination"]
    assert_equal "Le verger avance.", rows[message.id]["excerpt"]
    assert_nil rows[message.id]["share_url"], "pas de lien tant qu'il n'a pas été demandé"
    message.share!
    get "/api/v1/my/drafts"
    row = body.dig("my_drafts", "drafts").find { _1["id"] == message.id }
    assert_equal "/app/drafts/shared/#{message.share_token}?hub=#{@hub.id}", row["share_url"]
  end

  test "le composeur de message rouvre MON brouillon de CE tableau ; 404 sinon" do
    mine = draft_invoice(notify: "none")
    get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: mine.id }
    assert_response :success
    assert_equal [ mine.id, "Compte rendu", "none" ], body.dig("message_composer", "draft").values_at("id", "title", "notify_mode")

    get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: draft_invoice(user: @other_one).id }
    assert_response :not_found
    get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: draft_invoice(kind: "document", destination: @vault).id }
    assert_response :not_found
  end

  test "enregistrer met à jour le même brouillon ; programmer pose sa date" do
    mine = draft_invoice
    assert_no_difference -> { Draft.count } do
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft",
                                                    title: "Compte rendu v2", body: "<p>Encore mieux.</p>", notify: "none")
    end
    assert_response :success
    mine.reload
    assert_equal [ "Compte rendu v2", "none" ], [ mine.title, mine.notify_mode ]
    assert_match "Encore mieux.", mine.body.to_plain_text

    at_time = 3.days.from_now.change(hour: 9, min: 0)
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "schedule",
                                                  title: "Compte rendu v2", body: "<p>Encore mieux.</p>", publish_at: at_time.strftime("%Y-%m-%dT%H:%M"))
    assert_response :success
    assert mine.reload.scheduled?
  end

  test "publier un message repris : Draft#publish!, le brouillon disparaît" do
    mine = draft_invoice
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "publish",
                                                  title: "Compte rendu final", body: "<p>Publié.</p>", notify: "none")
    assert_response :created
    message = Recording.find(body.dig("message", "id"))
    assert_equal [ "Compte rendu final", @table.id, "Message" ], [ message.title, message.parent_id, message.recordable_type ]
    assert_not Draft.exists?(mine.id)
  end

  test "publier un document repris, dans son dossier" do
    mine = draft_invoice(kind: "document", destination: @vault, title: "Plan")
    get "/api/v1/my/projects/#{@project.id}/documents/new", params: { vault_id: @vault.id, draft_id: mine.id }
    assert_response :success
    assert_equal mine.id, body.dig("document_composer", "draft", "id")

    write("/my/projects/#{@project.id}/documents", vault_id: @vault.id, draft_id: mine.id, commit_action: "publish",
                                                   title: "Plan de plantation", body: "<p>Les haies.</p>")
    assert_response :created
    doc = Recording.find(body.dig("document", "id"))
    assert_equal [ "Plan de plantation", @vault.id ], [ doc.title, doc.parent_id ]
    assert_not Draft.exists?(mine.id)
  end

  test "reprendre le brouillon d'un autre : 404, rien ne bouge" do
    own = draft_invoice(user: @other_one)
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: own.id, commit_action: "publish", title: "X", body: "<p>x</p>")
    assert_response :not_found
    assert Draft.exists?(own.id)
  end

  # Paramètres forgés (#194, relecture sécurité) : jamais de 500.
  test "draft_id en liste ou en objet : 404, jamais 500 ; un id inconnu aussi" do
    mine = draft_invoice
    [ [ mine.id ], [ mine.id, mine.id ], { "id" => mine.id } ].each do |forge|
      get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: forge }
      assert_response :not_found, "GET draft_id=#{forge.inspect}"
      assert_no_difference -> { Draft.count } do
        assert_no_difference -> { Recording.count } do
          write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: forge, commit_action: "publish", title: "X", body: "<p>x</p>")
        end
      end
      assert_response :not_found, "POST draft_id=#{forge.inspect}"
    end
    get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: "0" }
    assert_response :not_found
  end

  test "notify_user_ids forgés : seuls les identifiants scalaires comptent" do
    mine = draft_invoice
    [ { "a" => 1 }, [ { "a" => 1 }, [ 2 ], @other_one.id.to_s ] ].each do |forge|
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft",
                                                    title: "T", body: "<p>x</p>", notify: "selected", notify_user_ids: forge)
      assert_response :success, "notify_user_ids=#{forge.inspect}"
    end
    assert_equal [ @other_one.id ], mine.reload.notify_user_ids
  end

  test "catégorie forgée en objet : ignorée, pas de 500" do
    mine = draft_invoice
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft",
                                                  title: "T", body: "<p>x</p>", category_id: { "id" => 1 })
    assert_response :success
    assert_nil mine.reload.message_category_id
  end

  test "titre, corps ou date qui ne sont pas du texte : 422 sur le champ, le brouillon ne bouge pas" do
    mine = draft_invoice
    { title: [ "a" ], body: { "x" => "y" }, publish_at: [ "2030-01-01T09:00" ] }.each do |field, forge|
      valid = { title: "T", body: "<p>x</p>", publish_at: 3.days.from_now.strftime("%Y-%m-%dT%H:%M") }
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "schedule", **valid, field => forge)
      assert_response :unprocessable_content, field.to_s
      assert_equal [ "invalid", field.to_s ], body.fetch("error").values_at("code", "field")
    end
    assert_equal [ "Compte rendu", false ], [ mine.reload.title, mine.scheduled? ]
  end

  def sending(user: @me, hub: @hub, name: "carte.txt", bytes: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  def records(draft) = draft.reload.body.body.attachments.map { _1.attachable.filename.to_s }

  # #194, relecture parité : un corps que l'éditeur React ne relit pas reste en v1.
  # Une pièce de toute nature (fichier, filet) et un tableau traversent l'éditeur : le
  # brouillon se reprend en React, vidéo ou cadre intégré compris (blocs gardés intacts).
  # Seule une image d'adresse relative (que l'éditeur dépouillerait) reste en v1.
  test "un brouillon avec une image d'adresse relative : lien v1, et le composeur v2 refuse de le rouvrir (404) ; filet, tableau et fichier se rouvrent" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    attached = draft_invoice(title: "Avec plan")
    attached.update!(body: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    rule = draft_invoice(title: "Avec filet")
    ActionText::RichText.where(record: rule).update_all(body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment><p>Après</p>))
    highlighted = draft_invoice(title: "Avec tableau")
    highlighted.update!(body: "<table><tbody><tr><td>x</td></tr></tbody></table>")
    video = draft_invoice(title: "Avec image relative")
    ActionText::RichText.where(record: video).update_all(body: %(<p>Avant</p><img src="pomme.png">))
    guard = draft_invoice(title: "Avec vidéo")
    ActionText::RichText.where(record: guard).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    simple = draft_invoice(title: "Simple")

    get "/api/v1/my/drafts"
    rows = body.dig("my_drafts", "drafts").index_by { _1["id"] }
    assert_equal [ false, "/open/draft/#{video.id}" ], rows[video.id].values_at("v2", "url")
    [ rule, highlighted ].each { |d| assert_equal true, rows[d.id]["v2"], d.title }
    assert_equal true, rows[simple.id]["v2"]
    assert_equal true, rows[attached.id]["v2"], "un fichier joint se reprend dans l'éditeur"
    assert_equal true, rows[guard.id]["v2"], "une vidéo se reprend dans l'éditeur : bloc gardé intact"

    [ video ].each do |d|
      get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: d.id }
      assert_response :not_found, d.title
      before = d.reload.body.body.to_html
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: d.id, commit_action: "draft", title: "X", body: "<p>dépouillé</p>")
      assert_response :not_found, d.title
      assert_equal before, d.reload.body.body.to_html, "#{d.title} : le corps ne bouge pas"
    end
  end

  test "le composeur rouvre un brouillon avec ses fichiers ; ils se gardent, s'ajoutent, se retirent, sans jamais attacher ceux d'un autre" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    mine = draft_invoice
    mine.update!(body: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))

    get "/api/v1/my/projects/#{@project.id}/messages/new", params: { board_id: @table.id, draft_id: mine.id }
    assert_response :success
    source = body.dig("message_composer", "draft", "body")
    record = Nokogiri::HTML5.fragment(source).at_css("action-text-attachment[sgid]")
    assert_equal "plan.png", record["filename"]
    assert_nil record["content"]

    # Gardé, plus un fichier neuf à moi.
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft", title: "T",
                                                  body: source + %(<action-text-attachment signed-id="#{sending}" filename="carte.txt"></action-text-attachment>))
    assert_response :success
    assert_equal %w[plan.png carte.txt], records(mine)

    # Le fichier d'une autre personne, d'un autre hub : 422, rien n'est écrit.
    before = mine.reload.body.body.to_html
    [ sending(user: @other_one), sending(hub: hubs(:catalunya)) ].each do |sign|
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft", title: "T",
                                                    body: %(<p>x</p><action-text-attachment signed-id="#{sign}"></action-text-attachment>))
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", body.dig("error", "code")
    end
    assert_equal before, mine.reload.body.body.to_html

    # Un sgid étranger à CE brouillon est retiré, et le fichier retiré s'en va.
    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, draft_id: mine.id, commit_action: "draft", title: "T",
                                                  body: %(<p>ok</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal [], records(mine)
  end

  test "un nouveau message ou document enregistré en brouillon garde ses fichiers neufs, et refuse ceux d'un autre" do
    write("/my/projects/#{@project.id}/messages", board_id: @table.id, commit_action: "draft", title: "T",
                                                  body: %(<p>x</p><action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", body.dig("error", "code")

    assert_difference -> { Draft.count }, 1 do
      write("/my/projects/#{@project.id}/messages", board_id: @table.id, commit_action: "draft", title: "T",
                                                    body: %(<p>x</p><action-text-attachment signed-id="#{sending}" filename="carte.txt"></action-text-attachment>))
    end
    assert_response :created
    assert_equal [ "carte.txt" ], records(Draft.order(:id).last)

    write("/my/projects/#{@project.id}/documents", vault_id: @vault.id, commit_action: "draft", title: "D",
                                                   body: %(<p>x</p><action-text-attachment signed-id="#{sending(hub: hubs(:catalunya))}"></action-text-attachment>))
    assert_response :unprocessable_content
  end

  test "un brouillon sans destination s'adopte dans le composeur qui le reprend, et publie là" do
    free = @me.drafts.create!(hub: @hub, kind: "message", title: "Idée libre", body: "<p>À ranger</p>")
    other_project = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @other_table = p.install_tool!(kind: "message_board", creator: @other_one).root_recording
      p
    end

    get "/api/v1/my/projects/#{other_project.id}/messages/new", params: { board_id: @other_table.id, draft_id: free.id }
    assert_response :success
    assert_equal free.id, body.dig("message_composer", "draft", "id")

    write("/my/projects/#{other_project.id}/messages", board_id: @other_table.id, draft_id: free.id, commit_action: "publish",
                                                       title: "Idée libre", body: "<p>À ranger</p>", notify: "none")
    assert_response :created
    message = Recording.find(body.dig("message", "id"))
    assert_equal @other_table.id, message.parent_id
    assert_not Draft.exists?(free.id), "le brouillon publié disparaît"
  end

  test "un brouillon qui a déjà SA destination ne s'adopte pas ailleurs" do
    mine = draft_invoice
    elsewhere = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @other_one).root_recording.tap { @elsewhere = p }
    end
    get "/api/v1/my/projects/#{@elsewhere.id}/messages/new", params: { board_id: elsewhere.id, draft_id: mine.id }
    assert_response :not_found
  end

  test "GET /drafts/:id : mon brouillon avec ses fichiers et sa destination ; celui d'un autre, 404" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.txt", content_type: "text/plain")
    free = @me.drafts.create!(hub: @hub, kind: "message", title: "Idée libre",
                                body: %(<p>À ranger</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    get "/api/v1/drafts/#{free.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    draft = body["draft"]
    assert_nil draft["destination"]
    assert_equal @hub.id, draft["hub_id"]
    assert_equal true, draft["editable_here"]
    assert_equal "plan.txt", Nokogiri::HTML5.fragment(draft["body"]).at_css("action-text-attachment")["filename"]

    located = draft_invoice
    get "/api/v1/drafts/#{located.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal({ "id" => @table.id, "title" => @table.title, "project_id" => @project.id, "project" => "Verger" }, body.dig("draft", "destination"))

    d = draft_invoice(user: @other_one, title: "Pas à moi")
    get "/api/v1/drafts/#{d.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end

  test "un brouillon que l'éditeur de l'app ne sait pas relire sort en lecture et l'écran ne le réécrit pas" do
    damaged = @me.drafts.create!(hub: @hub, kind: "message", title: "Titre 5", body: %(<h5>Petit titre</h5><p>Texte</p><img src="pomme.png">))
    before = damaged.reload.body.body.to_html
    get "/api/v1/drafts/#{damaged.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal false, body.dig("draft", "editable_here")
    assert_includes body.dig("draft", "body"), "Petit titre"

    patch "/api/v1/drafts/#{damaged.id}", params: { title: "Titre", body: "<p>écrasé</p>" },
                                        headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", body.dig("error", "code")
    assert_equal before, damaged.reload.body.body.to_html
    assert_equal "Titre 5", damaged.title

    # Le titre seul reste modifiable ; un client à jeton envoie le HTML qu'il veut.
    patch "/api/v1/drafts/#{damaged.id}", params: { title: "Titre" }, headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :success
    token = ApiToken.create!(user: @me, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    patch "/api/v1/drafts/#{damaged.id}", params: { body: "<p>Remplacé</p>" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    assert_includes damaged.reload.body.to_plain_text, "Remplacé"
  end

  test "POST /drafts sans destination garde les fichiers envoyés par moi et refuse les autres" do
    post "/api/v1/drafts", params: { title: "Libre", body: %(<p>x</p><action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) },
                           headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", body.dig("error", "code")

    post "/api/v1/drafts", params: { title: "Libre", body: %(<p>x</p><action-text-attachment signed-id="#{sending}" filename="carte.txt"></action-text-attachment>) },
                           headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :created
    free_draft = Draft.find(body.dig("draft", "id"))
    assert_nil free_draft.destination
    assert_equal [ "carte.txt" ], records(free_draft)
  end
end
