require "test_helper"

# v2, la Messagerie en React : FICHIERS ET NOTES VOCALES. Ce que ce banc gèle :
# - un message part avec des fichiers et/ou une note vocale, avec ou sans texte,
#   par des `signed_id` de `POST /direct_uploads` ;
# - un `signed_id` réservé par quelqu'un d'autre, pour un autre hub, sans
#   réservation API, ou dont les octets ne sont jamais arrivés n'attache RIEN ;
# - dans un salon, une ligne porte un fichier (les suivants font chacun leur
#   ligne, comme en v1) ; un message direct les porte tous ;
# - une note vocale doit être de l'audio ;
# - le message rend chaque fichier avec l'adresse durable de la v1 (un message
#   ancien chargé par `?before=` garde des images qui s'affichent), et une
#   conversation que je ne lis pas ne rend rien (404).
class ApiMyMessagingFilesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @project = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |u| p.project_memberships.create!(user: u) }
      p
    end
    @channel = Current.set(user: @other_one, hub: @hub) { @project.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording }
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  # Un envoi direct comme le fait l'écran : réserver, puis poser les octets.
  def sending(name = "plan.pdf", bytes = "%PDF-1.4 plan", type: "application/pdf", user: @me, hub: @hub, poser: true)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes)) if poser
    blob.signed_id
  end

  def write_channel(**params) = post("/api/v1/my/messaging/channels/#{@channel.id}/messages", params:, headers: ORIGIN, as: :json)
  def write_ping(**params) = post("/api/v1/my/messaging/pings/#{@conv.id}/messages", params:, headers: ORIGIN, as: :json)

  test "la réservation passe par /direct_uploads et rend un signed_id à moi" do
    post "/api/v1/direct_uploads", params: { filename: "photo.jpg", byte_size: 12, checksum: "abc", content_type: "image/jpeg" }, headers: ORIGIN, as: :json
    assert_response :created
    blob = ActiveStorage::Blob.find_signed(json["signed_id"])
    assert_equal({ "user_id" => @me.id, "hub_id" => @hub.id }, blob.metadata["api_upload"])
  end

  test "salon : des fichiers sans texte, le premier sur la ligne, chacun des suivants sur la sienne" do
    a = sending("plan.pdf")
    b = sending("photo.jpg", "jpeg", type: "image/jpeg")
    assert_difference -> { @channel.recordable.lines.count }, 2 do
      write_channel(files: [ a, b ])
    end
    assert_response :created
    file = json.dig("message", "files", 0)
    assert_equal "plan.pdf", file["name"]
    assert_equal "pdf", file["kind"]
    assert_match %r{\A/rails/active_storage/}, file["url"]
    assert_includes file["download"], "disposition=attachment"

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    kinds = json["messages"].flat_map { |m| m["files"].map { _1["kind"] } }
    assert_equal %w[pdf image], kinds
  end

  # Chrome annonce sa note `audio/webm;codecs=opus`. Le service Disk compare le type
  # réservé au type du PUT SANS ses paramètres : gardés, ils faisaient refuser (422)
  # les octets de toute note vocale. Ici, le vrai trajet de l'écran, PUT compris.
  test "une note vocale annoncée avec son codec s'envoie en entier, puis part dans un message direct" do
    [ "audio/webm;codecs=opus", "audio/mp4; codecs=mp4a.40.2", "audio/ogg; codecs=opus" ].each do |type|
      bytes = "OggS #{type}"
      post "/api/v1/direct_uploads", headers: ORIGIN, as: :json,
           params: { filename: "voice-note", byte_size: bytes.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type }
      assert_response :created
      booking = json
      put booking["upload_url"], params: bytes, headers: booking["headers"]
      assert_response :no_content, "les octets de #{type} sont refusés"
      assert_equal type.split(";").first, booking["content_type"]

      write_ping(voice_note: booking["signed_id"])
      assert_response :created, response.body
      assert json.dig("message", "voice_note").present?
    end
  end

  test "message direct : texte, fichiers et note vocale sur le même message" do
    note = sending("voice-note.webm", "OggS audio", type: "audio/webm")
    write_ping(rich_body: "<p>Voici</p>", files: [ sending("a.pdf"), sending("b.txt", "texte", type: "text/plain") ], voice_note: note)
    assert_response :created
    m = PingMessage.find(json.dig("message", "id"))
    assert_equal %w[a.pdf b.txt], m.files.map { _1.filename.to_s }
    assert m.voice_note.attached?
    assert_equal "Voici", json.dig("message", "body")
    assert_equal %w[pdf fichier], json.dig("message", "files").map { _1["kind"] }
    assert_match %r{\A/rails/active_storage/}, json.dig("message", "voice_note", "url")
  end

  test "une note vocale seule part ; une note qui n'est pas de l'audio est refusée" do
    write_channel(voice_note: sending("voice-note.webm", "OggS audio", type: "audio/webm"))
    assert_response :created
    assert_not_nil json.dig("message", "voice_note")

    assert_no_difference -> { CampfireLine.count } do
      write_channel(voice_note: sending("devis.pdf"))
    end
    assert_response :unprocessable_content
  end

  test "un signed_id d'une autre personne, d'un autre hub, hors API ou jamais envoyé n'attache rien" do
    elsewhere = Hub.where.not(id: @hub.id).first!
    raw = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt").signed_id
    refusal = {
      sending(user: @other_one) => "invalid_signed_id",
      sending(hub: elsewhere) => "invalid_signed_id",
      raw => "invalid_signed_id",
      "n-importe-quoi" => "invalid_signed_id",
      sending(poser: false) => "upload_incomplete"
    }
    refusal.each do |signed_id, code|
      assert_no_difference -> { CampfireLine.count + PingMessage.count + ActiveStorage::Attachment.count } do
        write_channel(rich_body: "<p>Avec</p>", files: [ signed_id ])
        assert_response :unprocessable_content
        assert_equal code, json.dig("error", "code")
        write_ping(voice_note: signed_id)
        assert_response :unprocessable_content
      end
    end
  end

  test "rien du tout : body_required ; trop de fichiers : too_many_files" do
    write_channel(rich_body: "<p></p>")
    assert_response :unprocessable_content
    assert_equal "body_required", json.dig("error", "code")

    write_ping(files: Array.new(21) { "x" })
    assert_response :unprocessable_content
    assert_equal "too_many_files", json.dig("error", "code")
  end

  test "un fichier d'une conversation que je ne lis pas : 404" do
    write_ping(files: [ sending("a.pdf") ])
    url = json.dig("message", "files", 0, "url")
    get url
    assert_includes [ 200, 302 ], response.status

    third_party = User.create!(email_address: "tiers-fichiers@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    other_conv.ping_messages.create!(creator: @other_one, body: "Privé")
    get "/api/v1/my/messaging/pings/#{other_conv.id}"
    assert_response :not_found
    post "/api/v1/my/messaging/pings/#{other_conv.id}/messages", params: { files: [ sending("b.pdf") ] }, headers: ORIGIN, as: :json
    assert_response :not_found

    @channel.update_columns(status: "trashed")
    get "/api/v1/my/messaging/channels/#{@channel.id}"
    assert_response :not_found
  end

  test "un message ancien, chargé par before : son adresse ne porte pas d'échéance et tient des jours" do
    write_channel(files: [ sending("haie.png", "PNG octets", type: "image/png") ])
    former = json.dig("message", "id")
    blob = ActiveStorage::Blob.find_by!(filename: "haie.png")
    30.times { |i| write_channel(rich_body: "<p>Ligne #{i}</p>") }

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    assert_not_includes json["messages"].map { _1["id"] }, former
    get "/api/v1/my/messaging/channels/#{@channel.id}?before=#{json["messages"].first["id"]}"
    file = json["messages"].find { _1["id"] == former }["files"].first
    helpers = Rails.application.routes.url_helpers
    assert_equal helpers.rails_blob_path(blob, disposition: "inline", only_path: true), file["url"]
    assert_equal helpers.rails_blob_path(blob, disposition: "attachment", only_path: true), file["download"]

    travel 3.days do
      get file["url"]
      assert_response :redirect
    end
  end

  test "dans un salon, seule la première ligne d'un envoi notifie ; les fichiers suivants ne préviennent pas une 2e fois" do
    @channel.subscriptions.find_or_create_by!(user: @other_one)
    Notification.where(recipient: @other_one).delete_all
    @channel.recordable.update_columns(last_activity_at: nil)

    write_channel(files: [ sending("a.pdf"), sending("b.pdf"), sending("c.pdf") ])
    assert_response :created
    assert_equal 1, Notification.where(recipient: @other_one, recording: @channel).count

    # La garde elle-même, sans la coalescence : une ligne de suite seule, salon
    # endormi, n'écrit rien ; la même sans le drapeau prévient.
    Notification.where(recipient: @other_one).delete_all
    @channel.recordable.update_columns(last_activity_at: nil)
    Current.set(user: @me, hub: @hub) do
      row = @channel.recordable.lines.new(creator: @me, sending_follow_up: true)
      row.attachment.attach(ActiveStorage::Blob.find_by!(filename: "b.pdf"))
      row.save!
    end
    assert_equal 0, Notification.where(recipient: @other_one).count
    Current.set(user: @me, hub: @hub) { @channel.recordable.lines.create!(creator: @me, body: "Coucou") }
    assert_equal 1, Notification.where(recipient: @other_one).count
  end

  test "bornes : 200 Mo par message, 25 Mo pour une note vocale" do
    big = ->(name, size, type = "application/pdf") { sending(name, type: type).tap { ActiveStorage::Blob.find_signed!(_1).update_columns(byte_size: size) } }
    write_ping(files: [ big.("a.pdf", 120.megabytes), big.("b.pdf", 90.megabytes) ])
    assert_response :unprocessable_content
    assert_equal "too_large_total", json.dig("error", "code")

    write_ping(voice_note: big.("voice-note.webm", 26.megabytes, "audio/webm"))
    assert_response :unprocessable_content
    assert_equal "voice_note_too_large", json.dig("error", "code")
    assert_equal 0, PingMessage.where(creator: @me).count

    write_ping(files: [ big.("c.pdf", 100.megabytes), big.("d.pdf", 100.megabytes) ])
    assert_response :created
  end
end
