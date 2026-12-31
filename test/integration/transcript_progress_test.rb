require "test_helper"
require "turbo/broadcastable/test_helper"

# #1111 (ISC-1030) — L'ÉCRAN DIT CE QUI SE PASSE PENDANT DES HEURES.
#
# Une transcription de cinq heures qui n'affiche rien est indistinguable d'une
# transcription morte — c'est ce qui a rendu le défaut du 03/09 invisible. La
# pastille d'état lit désormais la tranche EN COURS sur le total du plan, et
# elle vit dans `_stream`, diffusé à chaque tranche acquise par le flux Turbo
# déjà en place (rendu HORS requête : rien qui dépende du lecteur).
class TranscriptProgressTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper

  setup do
    @member = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @member)
    @project.project_memberships.create!(user: @member)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @member).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @member, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day")
    @entry = @recording.recordable
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 16))
    @transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @member, status: "processing")
  end

  # Un plan de 22 tranches (5 h 30 à 15 min), dont `done` acquises.
  def in_progress!(done:, total: 22)
    plan = total.times.map { |i| { "index" => i, "start" => i * 900.0, "end" => (i + 1) * 900.0 } }
    tranches = done.times.to_h { |i| [ i.to_s, { "segments" => [], "turns" => [], "embeddings" => {}, "seconds" => 1000 } ] }
    @transcript.update!(status: "processing", work: { "plan" => plan, "slices" => tranches })
  end

  def page!
    sign_in_as @member
    post switch_hub_path(@hub)
    # La fiche vit dans l'app React : l'état se lit dans `GET /api/v1/my/meetings/:id`.
    get "/api/v1/my/meetings/#{@recording.id}"
    assert_response :success
    @state = JSON.parse(response.body).dig("meeting", "transcript")
  end

  test "pendant le traitement, la pastille dit la tranche EN COURS sur le total du plan" do
    in_progress!(done: 4)
    page!

    assert_equal "transcription en cours… · tranche 5 sur 22", @state["status_label"]
  end

  test "la dernière tranche acquise, l'assemblage en cours lit encore « 22 sur 22 », jamais « 23 »" do
    in_progress!(done: 22)
    page!

    assert_equal "transcription en cours… · tranche 22 sur 22", @state["status_label"]
  end

  test "sans plan encore (conversion en cours), la pastille reste « transcription en cours… »" do
    page!

    assert_equal "transcription en cours…", @state["status_label"]
  end

  # #1092 — DEPUIS QUAND. Une transcription de deux heures qui n'affiche rien
  # est indistinguable d'une transcription morte : c'est ce qui a rendu le
  # défaut du 03/09 invisible. La mention vit dans `_stream`, donc elle se
  # rejoue à chaque tranche acquise, et elle ne dépend que du transcript.
  test "pendant le traitement, l'écran dit depuis combien de temps ça tourne" do
    @transcript.update!(processing_started_at: 2.hours.ago - 12.minutes)
    page!

    assert_match(/2 h 12/, @state["processing_since"])
  end

  test "la mention « depuis » disparaît dès que le transcript quitte l'état en cours" do
    @transcript.mark_failed!(:worker_lost, "worker tué")
    page!

    assert_nil @state["processing_since"]
    assert_match(/Le serveur a été redémarré pendant le traitement/, @state["failure"])
  end

  test "chaque tranche acquise se diffuse à tous les lecteurs, par le flux existant" do
    in_progress!(done: 4)

    assert_turbo_stream_broadcasts([ @entry, :transcript ], count: 1) do
      @transcript.slice_done!(4, segments: [], turns: [], embeddings: {}, seconds: 900)
    end
    assert_equal({ done: 5, current: 6, total: 22 }, @transcript.reload.slice_progress)
  end
end
