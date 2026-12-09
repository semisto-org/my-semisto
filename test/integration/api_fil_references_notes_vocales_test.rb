require "test_helper"

# v2, le fil d'un élément (message, tâche, document…) :
# - « Références » (v1 `shared/_recording_references`) : chaque endroit qui lie
#   l'élément, filtré sur les projets que la personne peut voir, jamais vers une
#   chose qu'elle ne peut pas ouvrir ;
# - la note vocale d'un commentaire (v1 `shared/_voice_recorder`) : lue par son
#   adresse signée, écrite par un envoi direct de CETTE personne pour CE hub, de
#   25 Mo au plus, et seulement si c'est un son.
class ApiFilReferencesNotesVocalesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ])
    Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre, access: "invite_only")
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      (@tableaux ||= {})[p.id] = p.install_tool!(kind: "message_board", creator: @autre).root_recording
      p
    end
  end

  def poster(projet, titre, corps: "<p>Rendez-vous samedi.</p>")
    Current.set(user: @autre, hub: projet.hub) do
      Message.post!(@tableaux.fetch(projet.id), creator: @autre, title: titre, body: corps, notify: "none")
    end
  end

  def lire(projet, message)
    get "/api/v1/my/projects/#{projet.id}/messages/#{message.id}"
    assert_response :success
    JSON.parse(response.body).fetch("project_message")
  end

  def envoi(nom = "voice-note.webm", octets = "OggS audio", type: "audio/webm", user: @moi, hub: @hub, taille: nil)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.update_columns(byte_size: taille) if taille
    blob.signed_id
  end

  def commenter(message, params)
    post "/api/v1/recordings/#{message.id}/comments", params: params, headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json
  end

  # ── Références ────────────────────────────────────────────────────────────

  test "un message cité ailleurs liste les endroits qui le lient, jamais ceux d'un projet fermé" do
    ouvert = projet("Verger partagé")
    ferme = projet("Cercle fermé", membres: [])
    cible = poster(ouvert, "Le plan")
    lien = %(<p>Voir <a href="/messages/#{cible.id}">le plan</a></p>)
    visible = poster(ouvert, "Récap", corps: lien)
    secret = poster(ferme, "Confidentiel", corps: lien)
    [ visible, secret ].each(&:sync_references!)
    assert secret.outgoing_references.exists?, "la référence existe bel et bien côté base"

    refs = lire(ouvert, cible)["references"]
    assert_equal [ visible.id ], refs.map { _1["id"] }
    assert_equal "Récap", refs.first["titre"]
    assert_equal "Verger partagé", refs.first["projet"]
    assert refs.first["genre"].present?
    assert_not_includes refs.to_json, "Confidentiel"
    assert_not_includes refs.to_json, "Cercle fermé"
  end

  test "un commentaire qui cite l'élément renvoie vers la chose commentée, si je peux l'ouvrir" do
    p = projet("Verger partagé")
    ferme = projet("Cercle fermé", membres: [])
    cible = poster(p, "Le plan")
    ouvrable = poster(p, "Fil ouvert")
    cache = poster(ferme, "Fil caché")
    [ ouvrable, cache ].each do |fil|
      Current.set(user: @autre, hub: @hub) { fil.comment!(creator: @autre, summon: false, body: %(<p><a href="/messages/#{cible.id}">le plan</a></p>)) }
    end
    refs = lire(p, cible)["references"]
    assert_equal [ ouvrable.id ], refs.map { _1["id"] }
    assert_equal "Fil ouvert", refs.first["titre"]
  end

  test "sans référence, la liste est vide" do
    p = projet("Verger")
    assert_equal [], lire(p, poster(p, "Seul"))["references"]
  end

  # ── Notes vocales ─────────────────────────────────────────────────────────

  test "un commentaire peut n'être qu'une note vocale ; la page la rend lisible" do
    p = projet("Verger")
    m = poster(p, "Vocal")
    commenter(m, { body: "", voice_note: envoi })
    assert_response :created
    comment = Recording.find(response.parsed_body.dig("recording", "id"))
    assert comment.recordable.voice_note.attached?
    note = lire(p, m)["commentaires"].first["note_vocale"]
    assert_match %r{\A/rails/active_storage/blobs/}, note["url"]
    assert note["type"].present?
    assert_equal "OggS audio".bytesize, note["taille"]
  end

  test "sans texte ni note : body_required ; le texte seul passe toujours" do
    p = projet("Verger")
    m = poster(p, "Texte")
    commenter(m, { body: "" })
    assert_response :unprocessable_content
    assert_equal "body_required", response.parsed_body.dig("error", "code")
    commenter(m, { body: "<p>Bonjour</p>" })
    assert_response :created
  end

  test "une note qui n'est pas un son, trop lourde, d'une autre personne ou d'un autre hub est refusée, sans commentaire à moitié posé" do
    p = projet("Verger")
    m = poster(p, "Refus")
    avant = Recording.where(parent_id: m.id).count
    refus = {
      envoi("devis.pdf", "%PDF", type: "application/pdf") => "invalid",
      envoi(taille: 26.megabytes) => "voice_note_too_large",
      envoi(user: @autre) => "invalid_signed_id",
      envoi(hub: hubs(:catalunya)) => "invalid_signed_id",
      "n-importe-quoi" => "invalid_signed_id"
    }
    refus.each do |signe, code|
      commenter(m, { body: "<p>Avec</p>", voice_note: signe })
      assert_response :unprocessable_content, code
      assert_equal code, response.parsed_body.dig("error", "code") if code != "invalid"
    end
    assert_equal avant, Recording.where(parent_id: m.id).count, "un refus ne laisse aucun commentaire"
  end
end
