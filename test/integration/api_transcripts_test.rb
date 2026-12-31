require "test_helper"

# ISC-816/824/825/822 — le transcript PAR L'API : le lire, en déposer un déjà
# fait, attribuer ses voix, via le recording de l'événement (patron
# AgendaItems/MeetingNotes). Le mandat d'autonomie veut que tout le nouveau soit
# pilotable au jeton ; ce qui ne l'est pas — le dépôt d'audio, l'empreinte
# elle-même — est DÉCLARÉ, avec sa raison.
#
# Le cœur du test, ce sont les REFUS NOMMÉS : un jeton parfaitement valide ne
# contourne aucune garde du modèle, l'API la traduit.
class ApiTranscriptsTest < ActionDispatch::IntegrationTest
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @first_one.id, @second_one.id ])
    @auth_one = { "Authorization" => "Bearer #{ApiToken.create!(user: @first_one, hub: @hub, name: "cli-un").raw_token}" }
    @auth_two = { "Authorization" => "Bearer #{ApiToken.create!(user: @second_one, hub: @hub, name: "cli-deux").raw_token}" }
  end

  def macwhisper
    [ { "speaker" => "Michael", "text" => "On attaque la parcelle sud." },
      { "speaker" => "Mohammad", "text" => "Le goutte-à-goutte revient à 2 400 € posé." } ]
  end

  def deposer(headers = @auth_one, rows = macwhisper)
    post "/api/v1/recordings/#{@recording.id}/transcript", headers: headers, params: { lines: rows }, as: :json
  end

  # ── Déposer et lire ─────────────────────────────────────────────────────────

  test "POST dépose un transcript {speaker, text} et rend ses voix" do
    deposer
    assert_response :created

    transcript = JSON.parse(response.body)["transcript"]
    assert_equal "ready", transcript["status"]
    assert_equal "uploaded", transcript["source"]
    assert_equal 2, transcript["voices_total"]
    assert_equal 0, transcript["voices_attributed"]
    assert_equal [ "Michael", "Mohammad" ], transcript["speakers"].map { |v| v["label"] }
    assert_equal "On attaque la parcelle sud.", transcript["lines"].first["text"]
  end

  test "GET rend le transcript à quiconque VOIT l'événement, avec les noms résolus" do
    deposer
    voice = @entry.reload.meeting_transcript.speakers.first
    voice.assign!(@second_one.id)

    get "/api/v1/recordings/#{@recording.id}/transcript", headers: @auth_two
    assert_response :success

    transcript = JSON.parse(response.body)["transcript"]
    assert_equal 1, transcript["voices_attributed"]
    assert_equal @second_one.display_name, transcript["lines"].first["speaker_name"]
  end

  test "sans transcript, c'est un 404 NOMMÉ — pas une enveloppe vide" do
    get "/api/v1/recordings/#{@recording.id}/transcript", headers: @auth_one
    assert_response :not_found
    assert_equal "transcript_not_found", JSON.parse(response.body).dig("error", "code")
  end

  # ── Attribuer les voix ──────────────────────────────────────────────────────

  test "PATCH voices attribue, et la confirmation ENRÔLE l'empreinte du hub (D16)" do
    deposer
    transcript = @entry.reload.meeting_transcript
    transcript.speakers.first.update!(embedding: [ 1.0, 0.2, 0.1, 0.0 ])

    assert_difference -> { VoicePrint.where(hub: @hub).count }, 1 do
      patch "/api/v1/recordings/#{@recording.id}/transcript/voices", headers: @auth_two,
            params: { voices: { transcript.speakers.first.id.to_s => @first_one.id } }, as: :json
    end
    assert_response :success
    assert_equal 1, JSON.parse(response.body).dig("transcript", "voices_attributed")
    assert VoicePrint.exists?(user: @first_one, hub: @hub)
  end

  test "l'API ne rend JAMAIS le vecteur d'une empreinte — elle dit seulement qu'il y en a une" do
    deposer
    transcript = @entry.reload.meeting_transcript
    transcript.speakers.first.update!(embedding: [ 1.0, 0.2, 0.1, 0.0 ])

    get "/api/v1/recordings/#{@recording.id}/transcript", headers: @auth_one
    voice = JSON.parse(response.body).dig("transcript", "speakers").first
    assert voice["has_embedding"]
    assert_not voice.key?("embedding"), "la biométrie ne sort pas de la base (D16)"
    assert_not response.body.include?("0.98")
  end

  # ── Les refus NOMMÉS ────────────────────────────────────────────────────────

  test "une charge utile qui n'a pas la forme {speaker, text} : 422 invalid_transcript" do
    post "/api/v1/recordings/#{@recording.id}/transcript", headers: @auth_one,
         params: { lines: [ { "text" => "sans locuteur" } ] }, as: :json

    assert_response :unprocessable_content
    assert_equal "invalid_transcript", JSON.parse(response.body).dig("error", "code")
  end

  test "un dépôt pendant que le pipeline tourne : 409 transcript_processing" do
    MeetingTranscript.create!(schedule_entry: @entry, created_by: @first_one, status: "processing")

    deposer
    assert_response :conflict
    assert_equal "transcript_processing", JSON.parse(response.body).dig("error", "code")
  end

  test "une voix qui n'est pas de ce transcript : 404 speaker_not_found" do
    deposer

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices", headers: @auth_one,
          params: { voices: { "999999" => @first_one.id } }, as: :json
    assert_response :not_found
    assert_equal "speaker_not_found", JSON.parse(response.body).dig("error", "code")
  end

  test "attribuer une voix à quelqu'un hors du hub : 422 not_a_participant" do
    deposer
    transcript = @entry.reload.meeting_transcript
    intruder = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices", headers: @auth_one,
          params: { voices: { transcript.speakers.first.id.to_s => intruder.id } }, as: :json
    assert_response :unprocessable_content
    assert_equal "not_a_participant", JSON.parse(response.body).dig("error", "code")
    assert_nil transcript.reload.speakers.first.user_id
  end

  test "hors du hub, l'événement n'existe pas : 404, même avec un transcript déposé" do
    closed = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle",
                            creator: @first_one, access: "invite_only")
    schedule = closed.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    hidden = Recording.compose!(bucket: closed, creator: @first_one, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Bureau")
    post "/api/v1/recordings/#{hidden.id}/transcript", headers: @auth_one, params: { lines: macwhisper }, as: :json
    assert_response :created

    foreign = User.create!(email_address: "ailleurs@exemple.org", password: "password123")
    hubs(:catalunya).memberships.create!(user: foreign)
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: foreign, hub: hubs(:catalunya), name: "cli-ailleurs").raw_token}" }
    get "/api/v1/recordings/#{hidden.id}/transcript", headers: auth
    assert_response :not_found
    get "/api/v1/recordings/#{hidden.id}/transcript/attribution", headers: auth
    assert_response :not_found
  end

  # ── Lecteur non membre du projet : la lecture s'ouvre, l'écriture non ───────

  test "non membre du projet : attribution, download et audio en 200, dépôt refusé" do
    # Un projet sur invitation dont @deux n'est pas membre : le hub l'OUVRE en lecture
    # (#1170), l'écriture reste aux membres.
    open = Project.create!(hub: @hub, name: "Cercle sur invitation", kind: "circle", creator: @first_one, access: "invite_only")
    open.project_memberships.create!(user: @first_one)
    schedule = open.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    rec = Recording.compose!(bucket: open, creator: @first_one, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Atelier ouvert")
    rec.recordable.designate_participants!([ @first_one.id ])
    post "/api/v1/recordings/#{rec.id}/transcript", headers: @auth_one, params: { lines: macwhisper }, as: :json
    assert_response :created
    transcript = rec.recordable.reload.meeting_transcript
    transcript.audio.attach(io: StringIO.new("bruit"), filename: "reunion.mp3", content_type: "audio/mpeg")

    get "/api/v1/recordings/#{rec.id}/transcript", headers: @auth_two
    assert_response :success
    get "/api/v1/recordings/#{rec.id}/transcript/attribution", headers: @auth_two
    assert_response :success
    get "/api/v1/recordings/#{rec.id}/transcript/download", headers: @auth_two
    assert_response :success
    get "/api/v1/recordings/#{rec.id}/transcript/audio", headers: @auth_two
    assert_response :redirect

    # Les écritures, elles, restent aux membres du projet : la ressource n'existe pas pour lui.
    post "/api/v1/recordings/#{rec.id}/transcript", headers: @auth_two, params: { lines: macwhisper }, as: :json
    assert_response :not_found
    patch "/api/v1/recordings/#{rec.id}/transcript/voices", headers: @auth_two,
          params: { voices: { transcript.speakers.first.id.to_s => @second_one.id } }, as: :json
    assert_response :not_found
    post "/api/v1/recordings/#{rec.id}/transcript/retry", headers: @auth_two
    assert_response :not_found
    post "/api/v1/recordings/#{rec.id}/transcript/contact", headers: @auth_two,
         params: { speaker_id: transcript.speakers.first.id, full_name: "Camille Exemple" }, as: :json
    assert_response :not_found
  end

  # ── Le dépôt d'audio : un plafond et des types ──────────────────────────────

  test "dépôt d'audio : un fichier qui n'est pas du son est refusé en 422 audio_type_invalid" do
    text = Rack::Test::UploadedFile.new(StringIO.new("pas du son"), "text/plain", original_filename: "notes.txt")
    post "/api/v1/recordings/#{@recording.id}/transcript/audio", headers: @auth_one, params: { audio: text }
    assert_response :unprocessable_content
    assert_equal "audio_type_invalid", JSON.parse(response.body).dig("error", "code")
    assert_nil @entry.reload.meeting_transcript
  end

  test "dépôt d'audio : au-delà du plafond, 422 audio_too_large" do
    controller = Api::V1::TranscriptsController
    cap = controller::AUDIO_MAX_BYTES
    silence_warnings { controller.const_set(:AUDIO_MAX_BYTES, 4) }
    big = Rack::Test::UploadedFile.new(StringIO.new("0123456789"), "audio/mpeg", original_filename: "long.mp3")
    post "/api/v1/recordings/#{@recording.id}/transcript/audio", headers: @auth_one, params: { audio: big }
    assert_response :unprocessable_content
    assert_equal "audio_too_large", JSON.parse(response.body).dig("error", "code")
  ensure
    silence_warnings { controller.const_set(:AUDIO_MAX_BYTES, cap) }
  end

  test "attribuer à une personne extérieure : un refus d'attribution ne laisse pas de contact orphelin" do
    deposer
    transcript = @entry.reload.meeting_transcript
    voice = transcript.speakers.first
    voice.define_singleton_method(:assign!) { |*| raise MeetingTranscriptSpeaker::NotAParticipant }
    assert_no_difference -> { Contact.where(hub: @hub).count } do
      assert_raises(MeetingTranscriptSpeaker::NotAParticipant) do
        transcript.assign_contact!(voice, nom: "Camille Exemple", email: "camille@exemple.org")
      end
    end
  end
end
