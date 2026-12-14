require "test_helper"

# v2 : « Mes brouillons » (GET /api/v1/my/drafts) et la reprise d'un brouillon
# dans le composeur React de son genre (`draft_id`, `RepriseDeBrouillon`).
# Ce que ce banc gèle :
# - la liste : mes brouillons de tous mes hubs, le plus récent d'abord, jamais
#   ceux d'un autre ; chacun dit où le reprendre (composeur v2 quand sa
#   destination est dans un projet que la v2 ouvre, éditeur v1 sinon) ;
# - le composeur rouvre MON brouillon de CE tableau ou de CE dossier, 404 sinon ;
# - enregistrer met à jour le même brouillon (choix rejoués), programmer pose sa
#   date, publier passe par `Draft#publish!` et le brouillon disparaît.
class ApiMesBrouillonsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @tableau = p.install_tool!(kind: "message_board", creator: @autre).root_recording
      @coffre = p.install_tool!(kind: "vault", creator: @autre).root_recording
      p
    end
    sign_in_as @moi
  end

  def brouillon(kind: "message", destination: @tableau, user: @moi, titre: "Compte rendu", **attrs)
    Draft.compose!(user: user, hub: @hub, kind: kind, destination: destination, title: titre, body: "<p>Le verger avance.</p>", **attrs)
  end

  def corps = JSON.parse(response.body)
  def ecrire(chemin, params) = post("/api/v1#{chemin}", params: params, headers: ORIGINE, as: :json)

  test "la liste : les miens, tous hubs, avec où les reprendre" do
    message = brouillon
    document = brouillon(kind: "document", destination: @coffre, titre: "Plan")
    sans_destination = @moi.drafts.create!(hub: @hub, kind: "message", title: "Ancien", body: "x")
    brouillon(user: @autre, titre: "Pas à moi")

    get "/api/v1/my/drafts"
    assert_response :success
    lignes = corps.dig("my_drafts", "brouillons").index_by { _1["id"] }
    assert_equal [ message.id, document.id, sans_destination.id ].sort, lignes.keys.sort
    assert_equal "/projets/#{@projet.id}/messages/nouveau?tableau=#{@tableau.id}&brouillon=#{message.id}", lignes[message.id]["url"]
    assert_equal "/projets/#{@projet.id}/documents/nouveau?dossier=#{@coffre.id}&brouillon=#{document.id}", lignes[document.id]["url"]
    assert_equal({ "project_id" => @projet.id, "project" => "Verger", "place" => @tableau.title }, lignes[message.id]["destination"])
    # Sans destination : sa page React (« Nouveau brouillon »), pas l'éditeur v1.
    # Elle dit son hub : une personne de plusieurs hubs n'a pas de hub par défaut pour lui.
    assert_equal [ true, "/brouillons/#{sans_destination.id}?hub=#{@hub.id}" ], lignes[sans_destination.id].values_at("v2", "url")
    assert_nil lignes[sans_destination.id]["destination"]
    assert_equal "Le verger avance.", lignes[message.id]["extrait"]
    assert_nil lignes[message.id]["share_url"], "pas de lien tant qu'il n'a pas été demandé"
    message.share!
    get "/api/v1/my/drafts"
    ligne = corps.dig("my_drafts", "brouillons").find { _1["id"] == message.id }
    assert_equal "/app/brouillons/partage/#{message.share_token}?hub=#{@hub.id}", ligne["share_url"]
  end

  test "le composeur de message rouvre MON brouillon de CE tableau ; 404 sinon" do
    mien = brouillon(notify: "none")
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: mien.id }
    assert_response :success
    assert_equal [ mien.id, "Compte rendu", "none" ], corps.dig("message_composer", "draft").values_at("id", "title", "notify_mode")

    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: brouillon(user: @autre).id }
    assert_response :not_found
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: brouillon(kind: "document", destination: @coffre).id }
    assert_response :not_found
  end

  test "enregistrer met à jour le même brouillon ; programmer pose sa date" do
    mien = brouillon
    assert_no_difference -> { Draft.count } do
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                    title: "Compte rendu v2", body: "<p>Encore mieux.</p>", notify: "none")
    end
    assert_response :success
    mien.reload
    assert_equal [ "Compte rendu v2", "none" ], [ mien.title, mien.notify_mode ]
    assert_match "Encore mieux.", mien.body.to_plain_text

    quand = 3.days.from_now.change(hour: 9, min: 0)
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "schedule",
                                                  title: "Compte rendu v2", body: "<p>Encore mieux.</p>", publish_at: quand.strftime("%Y-%m-%dT%H:%M"))
    assert_response :success
    assert mien.reload.scheduled?
  end

  test "publier un message repris : Draft#publish!, le brouillon disparaît" do
    mien = brouillon
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "publish",
                                                  title: "Compte rendu final", body: "<p>Publié.</p>", notify: "none")
    assert_response :created
    message = Recording.find(corps.dig("message", "id"))
    assert_equal [ "Compte rendu final", @tableau.id, "Message" ], [ message.title, message.parent_id, message.recordable_type ]
    assert_not Draft.exists?(mien.id)
  end

  test "publier un document repris, dans son dossier" do
    mien = brouillon(kind: "document", destination: @coffre, titre: "Plan")
    get "/api/v1/my/projects/#{@projet.id}/documents/new", params: { vault_id: @coffre.id, draft_id: mien.id }
    assert_response :success
    assert_equal mien.id, corps.dig("document_composer", "draft", "id")

    ecrire("/my/projects/#{@projet.id}/documents", vault_id: @coffre.id, draft_id: mien.id, commit_action: "publish",
                                                   title: "Plan de plantation", body: "<p>Les haies.</p>")
    assert_response :created
    doc = Recording.find(corps.dig("document", "id"))
    assert_equal [ "Plan de plantation", @coffre.id ], [ doc.title, doc.parent_id ]
    assert_not Draft.exists?(mien.id)
  end

  test "reprendre le brouillon d'un autre : 404, rien ne bouge" do
    sien = brouillon(user: @autre)
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: sien.id, commit_action: "publish", title: "X", body: "<p>x</p>")
    assert_response :not_found
    assert Draft.exists?(sien.id)
  end

  # Paramètres forgés (#194, relecture sécurité) : jamais de 500.
  test "draft_id en liste ou en objet : 404, jamais 500 ; un id inconnu aussi" do
    mien = brouillon
    [ [ mien.id ], [ mien.id, mien.id ], { "id" => mien.id } ].each do |forge|
      get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: forge }
      assert_response :not_found, "GET draft_id=#{forge.inspect}"
      assert_no_difference -> { Draft.count } do
        assert_no_difference -> { Recording.count } do
          ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: forge, commit_action: "publish", title: "X", body: "<p>x</p>")
        end
      end
      assert_response :not_found, "POST draft_id=#{forge.inspect}"
    end
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: "0" }
    assert_response :not_found
  end

  test "notify_user_ids forgés : seuls les identifiants scalaires comptent" do
    mien = brouillon
    [ { "a" => 1 }, [ { "a" => 1 }, [ 2 ], @autre.id.to_s ] ].each do |forge|
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                    title: "T", body: "<p>x</p>", notify: "selected", notify_user_ids: forge)
      assert_response :success, "notify_user_ids=#{forge.inspect}"
    end
    assert_equal [ @autre.id ], mien.reload.notify_user_ids
  end

  test "catégorie forgée en objet : ignorée, pas de 500" do
    mien = brouillon
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                  title: "T", body: "<p>x</p>", category_id: { "id" => 1 })
    assert_response :success
    assert_nil mien.reload.message_category_id
  end

  test "titre, corps ou date qui ne sont pas du texte : 422 sur le champ, le brouillon ne bouge pas" do
    mien = brouillon
    { title: [ "a" ], body: { "x" => "y" }, publish_at: [ "2030-01-01T09:00" ] }.each do |champ, forge|
      valides = { title: "T", body: "<p>x</p>", publish_at: 3.days.from_now.strftime("%Y-%m-%dT%H:%M") }
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "schedule", **valides, champ => forge)
      assert_response :unprocessable_content, champ.to_s
      assert_equal [ "invalid", champ.to_s ], corps.fetch("error").values_at("code", "field")
    end
    assert_equal [ "Compte rendu", false ], [ mien.reload.title, mien.scheduled? ]
  end

  def envoi(user: @moi, hub: @hub, nom: "carte.txt", octets: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  def pieces(draft) = draft.reload.body.body.attachments.map { _1.attachable.filename.to_s }

  # #194, relecture parité : un corps que l'éditeur React ne relit pas reste en v1.
  # Une pièce de toute nature (fichier, filet) et un tableau traversent l'éditeur : le
  # brouillon se reprend en React, vidéo ou cadre intégré compris (blocs gardés intacts).
  # Seule une image d'adresse relative (que l'éditeur dépouillerait) reste en v1.
  test "un brouillon avec une image d'adresse relative : lien v1, et le composeur v2 refuse de le rouvrir (404) ; filet, tableau et fichier se rouvrent" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    joint = brouillon(titre: "Avec plan")
    joint.update!(body: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    filet = brouillon(titre: "Avec filet")
    ActionText::RichText.where(record: filet).update_all(body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment><p>Après</p>))
    surligne = brouillon(titre: "Avec tableau")
    surligne.update!(body: "<table><tbody><tr><td>x</td></tr></tbody></table>")
    video = brouillon(titre: "Avec image relative")
    ActionText::RichText.where(record: video).update_all(body: %(<p>Avant</p><img src="pomme.png">))
    garde = brouillon(titre: "Avec vidéo")
    ActionText::RichText.where(record: garde).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    simple = brouillon(titre: "Simple")

    get "/api/v1/my/drafts"
    lignes = corps.dig("my_drafts", "brouillons").index_by { _1["id"] }
    assert_equal [ false, "/ouvrir/brouillon/#{video.id}" ], lignes[video.id].values_at("v2", "url")
    [ filet, surligne ].each { |d| assert_equal true, lignes[d.id]["v2"], d.title }
    assert_equal true, lignes[simple.id]["v2"]
    assert_equal true, lignes[joint.id]["v2"], "un fichier joint se reprend dans l'éditeur"
    assert_equal true, lignes[garde.id]["v2"], "une vidéo se reprend dans l'éditeur : bloc gardé intact"

    [ video ].each do |d|
      get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: d.id }
      assert_response :not_found, d.title
      avant = d.reload.body.body.to_html
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: d.id, commit_action: "draft", title: "X", body: "<p>dépouillé</p>")
      assert_response :not_found, d.title
      assert_equal avant, d.reload.body.body.to_html, "#{d.title} : le corps ne bouge pas"
    end
  end

  test "le composeur rouvre un brouillon avec ses fichiers ; ils se gardent, s'ajoutent, se retirent, sans jamais attacher ceux d'un autre" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    mien = brouillon
    mien.update!(body: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))

    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: mien.id }
    assert_response :success
    source = corps.dig("message_composer", "draft", "body")
    piece = Nokogiri::HTML5.fragment(source).at_css("action-text-attachment[sgid]")
    assert_equal "plan.png", piece["filename"]
    assert_nil piece["content"]

    # Gardé, plus un fichier neuf à moi.
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft", title: "T",
                                                  body: source + %(<action-text-attachment signed-id="#{envoi}" filename="carte.txt"></action-text-attachment>))
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(mien)

    # Le fichier d'une autre personne, d'un autre hub : 422, rien n'est écrit.
    avant = mien.reload.body.body.to_html
    [ envoi(user: @autre), envoi(hub: hubs(:catalunya)) ].each do |signe|
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft", title: "T",
                                                    body: %(<p>x</p><action-text-attachment signed-id="#{signe}"></action-text-attachment>))
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", corps.dig("error", "code")
    end
    assert_equal avant, mien.reload.body.body.to_html

    # Un sgid étranger à CE brouillon est retiré, et le fichier retiré s'en va.
    etranger = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft", title: "T",
                                                  body: %(<p>ok</p><action-text-attachment sgid="#{etranger.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal [], pieces(mien)
  end

  test "un nouveau message ou document enregistré en brouillon garde ses fichiers neufs, et refuse ceux d'un autre" do
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, commit_action: "draft", title: "T",
                                                  body: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: @autre)}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps.dig("error", "code")

    assert_difference -> { Draft.count }, 1 do
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, commit_action: "draft", title: "T",
                                                    body: %(<p>x</p><action-text-attachment signed-id="#{envoi}" filename="carte.txt"></action-text-attachment>))
    end
    assert_response :created
    assert_equal [ "carte.txt" ], pieces(Draft.order(:id).last)

    ecrire("/my/projects/#{@projet.id}/documents", vault_id: @coffre.id, commit_action: "draft", title: "D",
                                                   body: %(<p>x</p><action-text-attachment signed-id="#{envoi(hub: hubs(:catalunya))}"></action-text-attachment>))
    assert_response :unprocessable_content
  end

  test "un brouillon sans destination s'adopte dans le composeur qui le reprend, et publie là" do
    libre = @moi.drafts.create!(hub: @hub, kind: "message", title: "Idée libre", body: "<p>À ranger</p>")
    autre_projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @autre_tableau = p.install_tool!(kind: "message_board", creator: @autre).root_recording
      p
    end

    get "/api/v1/my/projects/#{autre_projet.id}/messages/new", params: { board_id: @autre_tableau.id, draft_id: libre.id }
    assert_response :success
    assert_equal libre.id, corps.dig("message_composer", "draft", "id")

    ecrire("/my/projects/#{autre_projet.id}/messages", board_id: @autre_tableau.id, draft_id: libre.id, commit_action: "publish",
                                                       title: "Idée libre", body: "<p>À ranger</p>", notify: "none")
    assert_response :created
    message = Recording.find(corps.dig("message", "id"))
    assert_equal @autre_tableau.id, message.parent_id
    assert_not Draft.exists?(libre.id), "le brouillon publié disparaît"
  end

  test "un brouillon qui a déjà SA destination ne s'adopte pas ailleurs" do
    mien = brouillon
    ailleurs = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @autre).root_recording.tap { @ailleurs = p }
    end
    get "/api/v1/my/projects/#{@ailleurs.id}/messages/new", params: { board_id: ailleurs.id, draft_id: mien.id }
    assert_response :not_found
  end

  test "GET /drafts/:id : mon brouillon avec ses fichiers et sa destination ; celui d'un autre, 404" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.txt", content_type: "text/plain")
    libre = @moi.drafts.create!(hub: @hub, kind: "message", title: "Idée libre",
                                body: %(<p>À ranger</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    get "/api/v1/drafts/#{libre.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    draft = corps["draft"]
    assert_nil draft["destination"]
    assert_equal @hub.id, draft["hub_id"]
    assert_equal true, draft["editable_here"]
    assert_equal "plan.txt", Nokogiri::HTML5.fragment(draft["body"]).at_css("action-text-attachment")["filename"]

    situe = brouillon
    get "/api/v1/drafts/#{situe.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal({ "id" => @tableau.id, "title" => @tableau.title, "project_id" => @projet.id, "project" => "Verger" }, corps.dig("draft", "destination"))

    d = brouillon(user: @autre, titre: "Pas à moi")
    get "/api/v1/drafts/#{d.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end

  test "un brouillon que l'éditeur de l'app ne sait pas relire sort en lecture et l'écran ne le réécrit pas" do
    abime = @moi.drafts.create!(hub: @hub, kind: "message", title: "Titre 5", body: %(<h5>Petit titre</h5><p>Texte</p><img src="pomme.png">))
    avant = abime.reload.body.body.to_html
    get "/api/v1/drafts/#{abime.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal false, corps.dig("draft", "editable_here")
    assert_includes corps.dig("draft", "body"), "Petit titre"

    patch "/api/v1/drafts/#{abime.id}", params: { title: "Titre", body: "<p>écrasé</p>" },
                                        headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", corps.dig("error", "code")
    assert_equal avant, abime.reload.body.body.to_html
    assert_equal "Titre 5", abime.title

    # Le titre seul reste modifiable ; un client à jeton envoie le HTML qu'il veut.
    patch "/api/v1/drafts/#{abime.id}", params: { title: "Titre" }, headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :success
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    patch "/api/v1/drafts/#{abime.id}", params: { body: "<p>Remplacé</p>" }, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }, as: :json
    assert_response :success
    assert_includes abime.reload.body.to_plain_text, "Remplacé"
  end

  test "POST /drafts sans destination garde les fichiers envoyés par moi et refuse les autres" do
    post "/api/v1/drafts", params: { title: "Libre", body: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: @autre)}"></action-text-attachment>) },
                           headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps.dig("error", "code")

    post "/api/v1/drafts", params: { title: "Libre", body: %(<p>x</p><action-text-attachment signed-id="#{envoi}" filename="carte.txt"></action-text-attachment>) },
                           headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json
    assert_response :created
    brouillon_libre = Draft.find(corps.dig("draft", "id"))
    assert_nil brouillon_libre.destination
    assert_equal [ "carte.txt" ], pieces(brouillon_libre)
  end
end
