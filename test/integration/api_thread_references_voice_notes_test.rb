require "test_helper"

# v2, le fil d'un élément (message, tâche, document…) :
# - « Références » (v1 `shared/_recording_references`) : chaque endroit qui lie
#   l'élément, filtré sur les projets que la personne peut voir, jamais vers une
#   chose qu'elle ne peut pas ouvrir ;
# - la note vocale d'un commentaire (v1 `shared/_voice_recorder`) : lue par son
#   adresse signée, écrite par un envoi direct de CETTE personne pour CE hub, de
#   25 Mo au plus, et seulement si c'est un son.
class ApiThreadReferencesVoiceNotesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @me
  end

  def project(name, members: [ @me ])
    Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      (@tables ||= {})[p.id] = p.install_tool!(kind: "message_board", creator: @other_one).root_recording
      p
    end
  end

  def poster(project, title, body: "<p>Rendez-vous samedi.</p>")
    Current.set(user: @other_one, hub: project.hub) do
      Message.post!(@tables.fetch(project.id), creator: @other_one, title: title, body: body, notify: "none")
    end
  end

  def read(project, message)
    get "/api/v1/my/projects/#{project.id}/messages/#{message.id}"
    assert_response :success
    JSON.parse(response.body).fetch("project_message")
  end

  def sending(name = "voice-note.webm", bytes = "OggS audio", type: "audio/webm", user: @me, hub: @hub, size: nil)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.update_columns(byte_size: size) if size
    blob.signed_id
  end

  def comment(message, params)
    post "/api/v1/recordings/#{message.id}/comments", params: params, headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s), as: :json
  end

  # ── Références ────────────────────────────────────────────────────────────

  test "un message cité ailleurs liste les endroits qui le lient, jamais ceux d'un projet fermé" do
    open = project("Verger partagé")
    closed = project("Cercle fermé", members: [])
    target = poster(open, "Le plan")
    link = %(<p>Voir <a href="/messages/#{target.id}">le plan</a></p>)
    visible = poster(open, "Récap", body: link)
    secret = poster(closed, "Confidentiel", body: link)
    [ visible, secret ].each(&:sync_references!)
    assert secret.outgoing_references.exists?, "la référence existe bel et bien côté base"

    refs = read(open, target)["references"]
    assert_equal [ visible.id ], refs.map { _1["id"] }
    assert_equal "Récap", refs.first["title"]
    assert_equal "Verger partagé", refs.first["project"]
    assert refs.first["kind"].present?
    assert_not_includes refs.to_json, "Confidentiel"
    assert_not_includes refs.to_json, "Cercle fermé"
  end

  test "un commentaire qui cite l'élément renvoie vers la chose commentée, si je peux l'ouvrir" do
    p = project("Verger partagé")
    closed = project("Cercle fermé", members: [])
    target = poster(p, "Le plan")
    workable = poster(p, "Fil ouvert")
    cache = poster(closed, "Fil caché")
    [ workable, cache ].each do |thread|
      Current.set(user: @other_one, hub: @hub) { thread.comment!(creator: @other_one, summon: false, body: %(<p><a href="/messages/#{target.id}">le plan</a></p>)) }
    end
    refs = read(p, target)["references"]
    assert_equal [ workable.id ], refs.map { _1["id"] }
    assert_equal "Fil ouvert", refs.first["title"]
  end

  test "sans référence, la liste est vide" do
    p = project("Verger")
    assert_equal [], read(p, poster(p, "Seul"))["references"]
  end

  # ── Notes vocales ─────────────────────────────────────────────────────────

  test "un commentaire peut n'être qu'une note vocale ; la page la rend lisible" do
    p = project("Verger")
    m = poster(p, "Vocal")
    comment(m, { body: "", voice_note: sending })
    assert_response :created
    comment = Recording.find(response.parsed_body.dig("recording", "id"))
    assert comment.recordable.voice_note.attached?
    note = read(p, m)["comments"].first["voice_note"]
    assert_match %r{\A/rails/active_storage/blobs/}, note["url"]
    assert note["type"].present?
    assert_equal "OggS audio".bytesize, note["size"]
  end

  test "sans texte ni note : body_required ; le texte seul passe toujours" do
    p = project("Verger")
    m = poster(p, "Texte")
    comment(m, { body: "" })
    assert_response :unprocessable_content
    assert_equal "body_required", response.parsed_body.dig("error", "code")
    comment(m, { body: "<p>Bonjour</p>" })
    assert_response :created
  end

  test "une note qui n'est pas un son, trop lourde, d'une autre personne ou d'un autre hub est refusée, sans commentaire à moitié posé" do
    p = project("Verger")
    m = poster(p, "Refus")
    before = Recording.where(parent_id: m.id).count
    refusal = {
      sending("devis.pdf", "%PDF", type: "application/pdf") => "invalid",
      sending(size: 26.megabytes) => "voice_note_too_large",
      sending(user: @other_one) => "invalid_signed_id",
      sending(hub: hubs(:catalunya)) => "invalid_signed_id",
      "n-importe-quoi" => "invalid_signed_id"
    }
    refusal.each do |sign, code|
      comment(m, { body: "<p>Avec</p>", voice_note: sign })
      assert_response :unprocessable_content, code
      assert_equal code, response.parsed_body.dig("error", "code") if code != "invalid"
    end
    assert_equal before, Recording.where(parent_id: m.id).count, "un refus ne laisse aucun commentaire"
  end
end
