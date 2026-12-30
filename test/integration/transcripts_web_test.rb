require "test_helper"

# T7 Réunions — le transcript par l'ÉCRAN : les pastilles du mockup Après, les
# deux dépôts (D8), la modale d'attribution avec son badge « reconnue », et la
# modale de lecture. Ouvert à tous ceux qui ont accès (aucune garde
# organisateurs) ; la borne réelle est la visibilité du recording.
class TranscriptsWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)
    @lecteur = users(:two)   # membre simple : c'est LUI qui prouve l'ouverture
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9, min: 30),
                   meeting_ended_at: 2.days.ago.change(hour: 16, min: 5))
  end

  def macwhisper
    [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le goutte-à-goutte revient à 2 400 € posé." } ]
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def flux_transcript = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :transcript ])

  # ── La section et ses pastilles ─────────────────────────────────────────────

  # ── Les deux dépôts (D8) ────────────────────────────────────────────────────

  test "un simple membre dépose un transcript déjà fait — le chemin de secours n'a pas de portier" do
    connecter(@lecteur)
    assert_broadcasts(flux_transcript, 1) do
      post schedule_entry_transcript_path(@recording), params: { transcript_json: macwhisper.to_json }
    end
    assert_redirected_to schedule_entry_path(@recording)

    transcript = @entry.reload.meeting_transcript
    assert transcript.ready?
    assert_equal "uploaded", transcript.source
    assert_equal @lecteur.id, transcript.created_by_id
  end

  test "le même JSON déposé en FICHIER passe par la même porte (formulaire multipart)" do
    file = Tempfile.new([ "transcript", ".json" ])
    file.write(macwhisper.to_json)
    file.rewind
    connecter(@lecteur)
    post schedule_entry_transcript_path(@recording), params: {
      transcript_file: Rack::Test::UploadedFile.new(file.path, "application/json")
    }

    assert_redirected_to schedule_entry_path(@recording)
    assert_equal 2, @entry.reload.meeting_transcript.voices_total
  end

  test "un JSON qui n'a pas la forme attendue est refusé, avec une phrase — pas une trace" do
    connecter(@lecteur)
    post schedule_entry_transcript_path(@recording), params: { transcript_json: "{\"nope\": 1}" }

    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("meeting_transcript.erreur_format"), flash[:alert]
    assert_nil @entry.reload.meeting_transcript
  end

  test "déposer un audio met un job en file sur la queue dédiée" do
    connecter(@lecteur)
    assert_enqueued_with(job: TranscriptionJob, queue: "transcription") do
      post audio_schedule_entry_transcript_path(@recording), params: { audio: audio }
    end
    assert @entry.reload.meeting_transcript.audio.attached?
  end

  # #1170 — l'événement EXISTE désormais pour qui n'est pas membre (« pas de projet
  # secret ») ; ce qu'on garde ici, c'est qu'il ne s'y DÉPOSE rien. Le refus vient
  # du modèle (`MeetingTranscript` inclut `ProjectWriteGuarded`), pas de l'écran.
  test "hors d'accès, on ne dépose rien — même si l'événement se lit" do
    closed, hidden = ecrire_en_tant_que(@orga) do
      project = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle",
                               creator: @orga, access: "invite_only")
      project.project_memberships.find_or_create_by!(user: @orga)
      schedule = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
      [ project, Recording.compose!(bucket: project, creator: @orga, parent: schedule,
        recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Bureau") ]
    end

    connecter(@lecteur)
    assert_no_difference -> { MeetingTranscript.count } do
      post schedule_entry_transcript_path(hidden), params: { transcript_json: macwhisper.to_json }
    end
    assert_response :forbidden
    assert_not closed.writable_by?(@lecteur)
  end

  # ── Les modales (D14) ───────────────────────────────────────────────────────

  # ISC-1017 — l'audio se sert derrière la MÊME frontière que la page.
  test "l'enregistrement n'est servi qu'à qui voit la réunion" do
    transcript = MeetingTranscript.deposer_audio!(entry: @entry, by: @orga, fichier: audio)
    transcript.mark_ready!(lines: macwhisper)

    connecter(@lecteur)
    get audio_file_schedule_entry_transcript_path(@recording)
    assert_response :redirect

    other_hub = hubs(:catalunya)
    intruder = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.find_or_create_by!(user: intruder, hub: other_hub) { |m| m.role = "admin" }
    sign_in_as intruder
    post switch_hub_path(other_hub)
    get audio_file_schedule_entry_transcript_path(@recording)
    assert_response :not_found
  end

  # ISC-1019 — l'attribution s'enregistre VOIX PAR VOIX : fermer l'onglet au
  # milieu d'une séance de vingt minutes ne coûte rien.
  test "attribuer UNE seule voix persiste, et rend le compteur rédigé" do
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: macwhisper)
    transcript.update!(source: "server")
    voice = transcript.speakers.first

    connecter(@lecteur)
    patch voices_schedule_entry_transcript_path(@recording),
          params: { voices: { voice.id.to_s => @orga.id } }, as: :json

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body["attributed"]
    assert_equal 2, body["total"]
    assert_equal "1 voix sur 2 attribuée", body["counter"]
    assert_equal [ { "id" => voice.id, "label" => "speaker_0", "name" => @orga.display_name,
                     "attributed" => true, "recognized" => false } ], body["voices"]
    assert_equal @orga.id, voice.reload.user_id
    assert_nil transcript.speakers.second.user_id
  end

  test "attribuer les voix : elles sont nommées, et l'empreinte s'enrôle" do
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: macwhisper)
    transcript.update!(source: "server")
    transcript.speakers.first.update!(embedding: [ 1.0, 0.2, 0.1, 0.0 ])
    voice = transcript.speakers.to_a

    connecter(@lecteur)
    assert_difference -> { VoicePrint.where(hub: @hub).count }, 1 do
      patch voices_schedule_entry_transcript_path(@recording),
            params: { voices: { voice.first.id.to_s => @orga.id, voice.second.id.to_s => @lecteur.id } }
    end

    assert_redirected_to voices_schedule_entry_transcript_path(@recording)
    assert_equal [ @orga.id, @lecteur.id ], transcript.reload.speakers.map(&:user_id)
    assert transcript.voices_complete?
    assert VoicePrint.exists?(user: @orga, hub: @hub)
  end

  test "attribuer une voix à quelqu'un hors du hub est refusé, nommément" do
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: macwhisper)
    intruder = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")

    connecter(@lecteur)
    patch voices_schedule_entry_transcript_path(@recording),
          params: { voices: { transcript.speakers.first.id.to_s => intruder.id } }

    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("meeting_transcript.erreur_participant"), flash[:alert]
    assert_nil transcript.reload.speakers.first.user_id
  end

  test "le téléchargement rend la MÊME forme plate, avec les noms attribués" do
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: macwhisper)
    transcript.speakers.first.attribuer!(@orga.id)

    connecter(@lecteur)
    get download_schedule_entry_transcript_path(@recording)

    assert_response :success
    rows = JSON.parse(response.body)
    assert_equal 2, rows.size
    assert_equal @orga.display_name, rows.first["speaker_name"]
    assert_equal "On attaque la parcelle sud.", rows.first["text"]
  end

  private

  def audio
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
  end
end
