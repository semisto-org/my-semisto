require "test_helper"

# Les slides d'un point (Michael, 2026-12-17) PAR L'API : joindre un PDF ou des
# images, avancer la slide PARTAGÉE de la réunion, projeter, retirer. Ouvert à
# qui écrit au projet, refusé à qui ne fait que le lire.
class ApiAgendaSlidesTest < ActionDispatch::IntegrationTest
  PDF = "%PDF-1.4\n%slides\n".b
  PNG = "\x89PNG\r\n\x1A\n".b + ("\x00" * 24)

  setup do
    @orga = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga, access: "invite_only")
    [ @orga, @membre ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule, title: "Semisto Day 12/2026",
      recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 5.hours.from_now, meeting_mode: true))
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    Current.set(user: @orga) do
      @point = @entry.agenda_items.create!(kind: "point", title: "L'écosystème", duration_minutes: 30, position: 0)
      @pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
    end
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @membre, hub: @hub, name: "cli-membre").raw_token}" }
  end

  def base(item = @point) = "/api/v1/recordings/#{@recording.id}/agenda_items/#{item.id}/slides"
  def json = JSON.parse(response.body)

  def envoi(nom, octets, type, user: @membre)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "un membre joint un PDF, avance la slide partagée, projette puis retire" do
    put base, params: { signed_ids: [ envoi("ecosysteme.pdf", PDF, "application/pdf") ], page_count: 12 }, headers: @auth, as: :json
    assert_response :success
    s = json["slides"]
    assert_equal [ "pdf", "ecosysteme.pdf", 12, 0 ], s.values_at("kind", "label", "count", "current_index")
    assert_equal @membre.display_name, s["uploaded_by"]

    patch "#{base}/position", params: { index: 2 }, headers: @auth, as: :json
    assert_response :success
    assert_equal 2, json["slides"]["current_index"]
    assert_equal @membre.display_name, json["slides"]["moved_by"]

    patch "#{base}/position", params: { index: 40 }, headers: @auth, as: :json
    assert_equal 11, json["slides"]["current_index"], "la position reste dans le jeu"

    put "#{base}/projection", headers: @auth
    assert_equal @membre.display_name, json["slides"]["projector"]
    delete "#{base}/projection", headers: @auth
    assert_nil json["slides"]["projector"]

    delete base, headers: @auth
    assert_response :no_content
    assert_nil @point.reload.slide_deck
  end

  test "des images comptent une slide chacune, et remplacer revient à la première" do
    put base, params: { signed_ids: [ envoi("a.pdf", PDF, "application/pdf") ], page_count: 3 }, headers: @auth, as: :json
    patch "#{base}/position", params: { index: 2 }, headers: @auth, as: :json
    put base, params: { signed_ids: [ envoi("1.png", PNG, "image/png"), envoi("2.png", PNG, "image/png") ] }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ "images", "2 images", 2, 0 ], json["slides"].values_at("kind", "label", "count", "current_index")
    assert_equal 2, json["slides"]["files"].size
  end

  test "la page de la réunion porte les slides du point" do
    put base, params: { signed_ids: [ envoi("ecosysteme.pdf", PDF, "application/pdf") ], page_count: 12 }, headers: @auth, as: :json
    get "/api/v1/my/meetings/#{@recording.id}", headers: @auth
    assert_response :success
    point = json["meeting"]["agenda"].find { |i| i["id"] == @point.id }
    assert_equal "ecosysteme.pdf", point["slides"]["label"]
    assert_nil json["meeting"]["agenda"].find { |i| i["id"] == @pause.id }["slides"]
  end

  test "une pause n'a pas de slides ; un fichier qui n'est ni PDF ni image est refusé" do
    put base(@pause), params: { signed_ids: [ envoi("a.pdf", PDF, "application/pdf") ], page_count: 1 }, headers: @auth, as: :json
    assert_response :unprocessable_content
    put base, params: { signed_ids: [ envoi("notes.txt", "texte", "text/plain") ] }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_nil @point.reload.slide_deck
  end

  test "un fichier envoyé par quelqu'un d'autre ne s'attache pas" do
    put base, params: { signed_ids: [ envoi("a.pdf", PDF, "application/pdf", user: @orga) ], page_count: 1 }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", json.dig("error", "code")
  end

  test "qui ne fait que lire le projet ne joint rien" do
    lecteur = User.create!(email_address: "lecteur.slides@exemple.org", first_name: "Lou", last_name: "Exemple", password: "password")
    Membership.create!(user: lecteur, hub: @hub, role: "member")
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: lecteur, hub: @hub, name: "cli-lecteur").raw_token}" }
    put base, params: { signed_ids: [ envoi("a.pdf", PDF, "application/pdf", user: lecteur) ], page_count: 1 }, headers: auth, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_nil @point.reload.slide_deck
  end
end
