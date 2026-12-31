require "test_helper"

# v2, les gestes d'un COMMENTAIRE sur la page d'un message (et de tout élément
# qui porte le fil `RecordingThread`) et « Vu par ». L'écran ne donne que ce que
# le serveur accorderait : chaque commentaire porte ses droits (`can_edit`,
# `can_trash`), lus sur les prédicats du modèle que le PATCH et le DELETE de la
# spine appliquent aussi, si bien qu'un jeton ne peut pas plus que l'écran.
class ApiThreadCommentActionsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ])
    Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @table = p.install_tool!(kind: "message_board", creator: @other_one).root_recording
      p
    end
  end

  def poster(project, title = "Plantation")
    Current.set(user: @other_one, hub: @hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: @table, recordable: Message.new, title: title).tap do |r|
        r.recordable.update!(body: "<p>Rendez-vous samedi.</p>")
      end
    end
  end

  def comment(message, par:, texte: "<p>Je viens.</p>")
    Current.set(user: par, hub: message.bucket.hub) do
      Recording.compose!(bucket: message.bucket, creator: par, parent: message, recordable: Comment.new(body: texte))
    end
  end

  def read(project, message)
    get "/api/v1/my/projects/#{project.id}/messages/#{message.id}"
    assert_response :success
    JSON.parse(response.body)["project_message"]
  end

  def request_headers(project) = ORIGIN.merge("X-Hub-Id" => project.hub_id.to_s)

  # `Comment#body` est un RichText : son contenu HTML est `body.body`.
  def body_of(recording) = recording.recordable.reload.body.body.to_html

  def code = JSON.parse(response.body).dig("error", "code")

  test "chaque commentaire dit ce que je peux en faire : le mien se corrige et se jette, celui d'un autre non" do
    p = projet("Verger")
    m = poster(p)
    mine = comment(m, par: @me, texte: "<p>Le mien</p>")
    other = comment(m, par: @other_one, texte: "<p>Le sien</p>")

    comments = read(p, m)["commentaires"].index_by { _1["id"] }
    assert comments[mine.id]["can_edit"]
    assert comments[mine.id]["can_trash"]
    assert_includes comments[mine.id]["source_html"], "Le mien"
    assert comments[mine.id]["can_boost"]
    assert_not comments[other.id]["can_edit"]
    assert_not comments[other.id]["can_trash"]
    assert_nil comments[other.id]["source_html"]
    assert comments[other.id]["can_boost"]
  end

  test "un lecteur qui n'est pas membre du projet ne peut rien sur les commentaires" do
    p = projet("Standard fermé", membres: [])
    m = poster(p)
    c = comment(m, par: @other_one)

    record = read(p, m)["commentaires"].first
    assert_not record["can_boost"]
    assert_not record["can_edit"]
    assert_not record["can_trash"]

    patch "/api/v1/recordings/#{c.id}", params: { body: "<p>Détourné</p>" }, headers: request_headers(p), as: :json
    assert_response :forbidden
    assert_equal "not_editable", code
    delete "/api/v1/recordings/#{c.id}", headers: request_headers(p)
    assert_response :forbidden
    assert_equal "not_trashable", code
    post "/api/v1/recordings/#{c.id}/boost", params: { content: "👍" }, headers: request_headers(p), as: :json
    assert_response :forbidden
    assert_equal "read_only_project", code
    assert_includes c.reload.recordable.body.to_s, "Je viens"
  end

  # Un agent (jeton Bearer) lit le corps BRUT d'un commentaire, corrige une faute et le renvoie :
  # la vidéo ou le cadre intégré stocké (qu'il a lu tel quel) ne doit pas disparaître en silence.
  test "jeton Bearer : corriger un commentaire garde son cadre intégré stocké, une seule fois" do
    p = projet("Verger")
    m = poster(p)
    frame = %(<iframe src="https://exemple.org/carte"></iframe>)
    c = comment(m, par: @me, texte: "<p>Avant</p>")
    ActionText::RichText.where(record: c.recordable, name: "body").update_all(body: %(<p>Avant</p>#{frame}))
    token = ApiToken.create!(user: @me, hub: @hub, name: "agent")
    bearer_headers = { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }

    get "/api/v1/recordings/#{c.id}", headers: bearer_headers
    assert_response :success
    read = JSON.parse(response.body)
    assert_includes read.to_json, "iframe", "le client Bearer lit le corps brut"
    raw = body_of(c)

    patch "/api/v1/recordings/#{c.id}", params: { body: raw.sub("Avant", "Après") }, headers: bearer_headers, as: :json
    assert_response :success
    body = body_of(c)
    assert_includes body, "Après"
    assert_equal 1, body.scan(frame).size, "l'iframe stockée reste intacte, une fois"

    patch "/api/v1/recordings/#{c.id}", params: { body: "#{body}#{frame}" }, headers: bearer_headers, as: :json
    assert_response :success
    assert_equal 1, body_of(c).scan(frame).size, "un exemplaire de plus ne s'invente pas"
  end

  test "jeton Bearer : un cadre intégré brut qui n'est pas dans le corps stocké est retiré" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @me, texte: "<p>Avant</p>")
    token = ApiToken.create!(user: @me, hub: @hub, name: "agent")

    patch "/api/v1/recordings/#{c.id}", params: { body: %(<p>Après</p><iframe src="https://exemple.org/neuf"></iframe>) },
                                        headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }, as: :json
    assert_response :success
    assert_no_match(/<iframe/, body_of(c))
    assert_includes body_of(c), "Après"
  end

  test "un cadre intégré brut d'un AUTRE commentaire est retiré" do
    p = projet("Verger")
    m = poster(p)
    frame = %(<iframe src="https://exemple.org/carte"></iframe>)
    elsewhere = comment(m, par: @me, texte: "<p>Ailleurs</p>")
    ActionText::RichText.where(record: elsewhere.recordable, name: "body").update_all(body: %(<p>Ailleurs</p>#{frame}))
    here = comment(m, par: @me, texte: "<p>Ici</p>")
    token = ApiToken.create!(user: @me, hub: @hub, name: "agent")

    patch "/api/v1/recordings/#{here.id}", params: { body: %(<p>Ici</p>#{frame}) },
                                          headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }, as: :json
    assert_response :success
    assert_no_match(/<iframe/, body_of(here))
  end

  test "modifier son commentaire : le corps change, les mentions suivent ; vide refusé" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @me)

    patch "/api/v1/recordings/#{c.id}", params: { body: "<p>Corrigé, @#{@other_one.handle} aussi</p>" }, headers: request_headers(p), as: :json
    assert_response :success
    assert_includes c.reload.recordable.body.to_s, "Corrigé"
    assert Mention.exists?(mentionable: c, mentioned_user: @other_one)

    patch "/api/v1/recordings/#{c.id}", params: { body: "<p> </p>" }, headers: request_headers(p), as: :json
    assert_response :unprocessable_content
    assert_equal "body_required", code
    assert_includes c.reload.recordable.body.to_s, "Corrigé"
  end

  test "modifier le commentaire d'un autre : 403 not_editable, le corps ne bouge pas" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @other_one, texte: "<p>Intact</p>")
    patch "/api/v1/recordings/#{c.id}", params: { body: "<p>Détourné</p>" }, headers: request_headers(p), as: :json
    assert_response :forbidden
    assert_equal "not_editable", code
    assert_includes c.reload.recordable.body.to_s, "Intact"
  end

  test "un fichier neuf joint à la correction est résolu, un fichier d'un autre refusé" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @me)
    patch "/api/v1/recordings/#{c.id}", params: { body: %(<p>Voir</p><action-text-attachment signed-id="pas-un-vrai"></action-text-attachment>) }, headers: request_headers(p), as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
  end

  test "mettre son commentaire à la corbeille : 204, il quitte le fil ; celui d'un autre, 403 not_trashable" do
    p = projet("Verger")
    m = poster(p)
    mine = comment(m, par: @me)
    other = comment(m, par: @other_one)

    delete "/api/v1/recordings/#{other.id}", headers: request_headers(p)
    assert_response :forbidden
    assert_equal "not_trashable", code
    assert_equal 2, read(p, m)["commentaires"].size

    delete "/api/v1/recordings/#{mine.id}", headers: request_headers(p)
    assert_response :no_content
    assert_equal [ other.id ], read(p, m)["commentaires"].map { _1["id"] }
  end

  test "réagir à un commentaire et retirer sa réaction ; on ne retire pas celle d'un autre" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @other_one)
    Current.set(user: @other_one, hub: @hub) { c.boost!(booster: @other_one, content: "🎉") }

    post "/api/v1/recordings/#{c.id}/boost", params: { content: "👍" }, headers: request_headers(p), as: :json
    assert_response :created
    boosts = read(p, m)["commentaires"].first["boosts"]
    assert_equal [ [ "🎉", false ], [ "👍", true ] ], boosts.map { [ _1["content"], _1["mine"] ] }

    delete "/api/v1/recordings/#{c.id}/boost", params: { boost_id: boosts.first["id"] }, headers: request_headers(p), as: :json
    assert_response :not_found
    assert_equal "boost_not_found", code
    delete "/api/v1/recordings/#{c.id}/boost", params: { boost_id: boosts.last["id"] }, headers: request_headers(p), as: :json
    assert_response :no_content
    assert_equal [ "🎉" ], read(p, m)["commentaires"].first["boosts"].map { _1["content"] }
  end

  test "signet : posé et retiré, et le fil le dit pour moi seulement" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @other_one)
    assert_not read(p, m)["commentaires"].first["bookmarked"]
    post "/api/v1/recordings/#{c.id}/bookmark", headers: request_headers(p)
    assert_response :created
    assert read(p, m)["commentaires"].first["bookmarked"]
    delete "/api/v1/recordings/#{c.id}/bookmark", headers: request_headers(p)
    assert_response :success
    assert_not read(p, m)["commentaires"].first["bookmarked"]
  end

  test "« Prévenus » : les cités et les abonnés du porteur, jamais l'auteur" do
    p = projet("Verger")
    m = poster(p)
    Current.set(user: @other_one, hub: @hub) { m.subscribe!(@other_one) }
    c = comment(m, par: @me)
    record = read(p, m)["commentaires"].first
    assert_equal c.id, record["id"]
    assert_includes record["notified"], @other_one.display_name
    assert_not_includes record["notified"], @me.display_name
  end

  test "« Vu par » : les lecteurs après qu'ils ont ouvert la page, sans l'auteur ; « Pas encore vu » : les membres restants" do
    third_party = User.create!(email_address: "tiers-fil@exemple.org", full_name: "Tiers Exemple", password: "secret123")
    @hub.memberships.create!(user: third_party, role: "member")
    p = projet("Verger", membres: [ @me, third_party ])
    m = poster(p)

    # Rien n'est lu tant que personne n'a ouvert la page ; l'écran pose « lu » à l'ouverture.
    assert_equal [], read(p, m)["lecteurs"]["seen"]
    post "/api/v1/recordings/#{m.id}/read", headers: request_headers(p)
    assert_response :no_content
    readers = read(p, m)["lecteurs"]
    assert_equal [ @me.id ], readers["seen"].map { _1["id"] }
    assert readers["seen"].first["first_seen_at"].present?
    assert_equal [ third_party.id ], readers["not_seen"].map { _1["id"] }
    assert_not_includes readers["seen"].map { _1["id"] } + readers["not_seen"].map { _1["id"] }, @other_one.id
  end

  test "pas de lecteurs hors du hub du projet : un projet d'un hub dont je ne suis pas membre reste un 404" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    q = Current.set(user: @other_one, hub: elsewhere) do
      pr = Project.create!(hub: elsewhere, name: "Secret", kind: "circle", creator: @other_one, access: "invite_only")
      pr.project_memberships.find_or_create_by!(user: @other_one)
      @table = pr.install_tool!(kind: "message_board", creator: @other_one).root_recording
      pr
    end
    m = Current.set(user: @other_one, hub: elsewhere) do
      Recording.compose!(bucket: q, creator: @other_one, parent: @table, recordable: Message.new, title: "Confidentiel")
    end
    get "/api/v1/my/projects/#{q.id}/messages/#{m.id}"
    assert_response :not_found
    assert_not_includes response.body, "lecteurs"
  end

  # ── Relecture de #273 : le jeton Bearer, les pièces, l'autre hub ──

  # Un jeton n'a pas de cookie : une session à part, sans celle de `setup`.
  def with_token(user: @me, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "fil", scopes: %w[projecto])
    session = open_session
    [ session, { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => hub.id.to_s } ]
  end

  def blob_attached(name)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: name, content_type: "image/png")
  end

  def piece(blob) = %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)

  test "jeton Bearer : corriger et jeter le commentaire d'un autre est refusé, comme à l'écran" do
    p = projet("Verger")
    m = poster(p)
    c = comment(m, par: @other_one, texte: "<p>Intact</p>")
    session, token_headers = with_token

    session.patch "/api/v1/recordings/#{c.id}", params: { body: "<p>Détourné</p>" }, headers: token_headers, as: :json
    assert_equal 403, session.response.status
    assert_equal "not_editable", JSON.parse(session.response.body).dig("error", "code")

    session.delete "/api/v1/recordings/#{c.id}", headers: token_headers
    assert_equal 403, session.response.status
    assert_equal "not_trashable", JSON.parse(session.response.body).dig("error", "code")

    assert_includes c.reload.recordable.body.to_s, "Intact"
    assert_equal "active", c.reload.status
  end

  test "jeton Bearer : réagir au commentaire d'un projet dont je ne suis pas membre est refusé" do
    p = projet("Standard fermé", membres: [])
    m = poster(p)
    c = comment(m, par: @other_one)
    session, token_headers = with_token

    session.post "/api/v1/recordings/#{c.id}/boost", params: { content: "👍" }, headers: token_headers, as: :json
    assert_equal 403, session.response.status
    assert_equal "read_only_project", JSON.parse(session.response.body).dig("error", "code")
    assert_equal 0, c.boosts.count
  end

  test "corriger : un sgid pris dans un autre commentaire est retiré, le fichier déjà joint est gardé" do
    p = projet("Verger")
    m = poster(p)
    kept = blob_attached("gardee.png")
    foreign = blob_attached("etrangere.png")
    mine = comment(m, par: @me, texte: "<p>Mon plan</p>#{piece(kept)}")
    neighbour = comment(m, par: @me, texte: "<p>Son plan</p>#{piece(foreign)}")

    patch "/api/v1/recordings/#{mine.id}", params: { body: "<p>Corrigé</p>#{piece(kept)}#{piece(foreign)}" }, headers: request_headers(p), as: :json
    assert_response :success
    assert_equal %w[gardee.png], mine.reload.recordable.body.body.attachments.map { _1.attachable.filename.to_s }
    assert_includes mine.recordable.body.to_s, "Corrigé"
    assert_equal %w[etrangere.png], neighbour.reload.recordable.body.body.attachments.map { _1.attachable.filename.to_s }
  end

  test "corriger le commentaire d'un projet d'un autre hub : 404, le corps ne bouge pas" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    q = Current.set(user: @other_one, hub: elsewhere) do
      pr = Project.create!(hub: elsewhere, name: "Secret", kind: "circle", creator: @other_one, access: "invite_only")
      pr.project_memberships.find_or_create_by!(user: @other_one)
      @table = pr.install_tool!(kind: "message_board", creator: @other_one).root_recording
      pr
    end
    m = Current.set(user: @other_one, hub: elsewhere) do
      Recording.compose!(bucket: q, creator: @other_one, parent: @table, recordable: Message.new, title: "Confidentiel")
    end
    c = comment(m, par: @other_one, texte: "<p>Secret</p>")

    at_me = projet("Verger")
    patch "/api/v1/recordings/#{c.id}", params: { body: "<p>Détourné</p>" }, headers: request_headers(at_me), as: :json
    assert_response :not_found
    delete "/api/v1/recordings/#{c.id}", headers: request_headers(at_me)
    assert_response :not_found
    assert_includes c.reload.recordable.body.to_s, "Secret"
    assert_equal "active", c.reload.status
  end
end
