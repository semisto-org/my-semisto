require "test_helper"

# #1112 (ISC-1032) — LA NOTIFICATION MÈNE AU BON ENDROIT, ET DIT QUOI FAIRE.
#
# Le compagnon écran du banc modèle : la ligne se lit en français dans « Hey ! »,
# elle porte la CAUSE quand ça a raté (traduite, #1075 — jamais une trace nue),
# elle porte le geste qui reste quand c'est prêt (« 2 voix à attribuer »), et la
# suivre ouvre la page de la réunion.
#
# La cause et le compte des voix sont DÉRIVÉS au rendu, pas gelés dans la
# notification : une transcription relancée et réussie ne garde pas, sous une
# vieille ligne, la cause d'un échec réparé. Deux probes le tiennent.
class TranscriptNotificationWebTest < ActionDispatch::IntegrationTest
  setup do
    @depositor = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @depositor)
    [ @depositor, @other_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @depositor).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @depositor, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @depositor.id, @other_one.id ])
    @transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @depositor, status: "processing")
  end

  def lignes
    [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le goutte-à-goutte revient à 2 400 € posé." } ]
  end

  def sign_in(user = @depositor)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def hey!
    get panneau_notifications_path
    assert_response :success
  end

  # ── La ligne, telle qu'elle se lit ─────────────────────────────────────────

  test "la réussite se lit en français et dit combien de voix restent à attribuer" do
    @transcript.mark_ready!(lines: lignes)
    sign_in
    hey!

    assert_select "[data-testid=notif-item]" do
      assert_select "*", text: /La transcription est prête/
      assert_select "*", text: /Semisto Day — automne/
    end
    assert_select "[data-testid=notif-transcript-hint]", text: "2 voix à attribuer"
  end

  test "rien à attribuer, rien à réclamer : pas de complément quand les voix sont toutes posées" do
    @transcript.mark_ready!(lines: lignes)
    @transcript.speakers.each_with_index { |voice, i| voice.update!(user_id: [ @depositor, @other_one ][i].id) }
    sign_in
    hey!

    assert_select "[data-testid=notif-transcript-hint]", false,
                  "une ligne qui réclame zéro voix fait perdre le clic qu'elle appelle"
  end

  test "l'échec NOMME sa cause, jamais la trace du serveur" do
    @transcript.mark_failed!(:ffmpeg_failed, "ffmpeg: Invalid data found when processing input")
    sign_in
    hey!

    assert_select "*", text: /La transcription a échoué/
    assert_select "[data-testid=notif-transcript-hint]",
                  text: /Le serveur n'a pas réussi à lire ce fichier audio/
    assert_select "[data-testid=notif-transcript-hint]", text: /Invalid data found/, count: 0
  end

  test "la chaîne indisponible se lit comme telle, pas comme une panne" do
    @transcript.mark_unavailable!(detail: "whisper-cli, sherpa-onnx")
    sign_in
    hey!

    assert_select "*", text: /La transcription serveur est indisponible/
    assert_select "[data-testid=notif-transcript-hint]", text: /n'est pas installée sur ce serveur/
  end

  test "sans acteur, aucun avatar ni nom ne s'invite en tête de ligne" do
    @transcript.mark_ready!(lines: lignes)
    sign_in
    hey!

    assert_select "[data-testid=notif-item] [data-testid=notif-avatar]", false,
                  "le serveur a fini de calculer : coller un visage dessus serait un mensonge"
  end

  # ── La cause est DÉRIVÉE, pas gelée ────────────────────────────────────────

  test "une transcription relancée et réussie ne laisse plus la cause de l'échec réparé" do
    @transcript.mark_failed!(:whisper_failed, "arrêt en route")
    @transcript.start_processing!
    @transcript.mark_ready!(lines: lignes)
    sign_in
    hey!

    assert_select "[data-testid=notif-transcript-hint]", text: /Relancer suffit souvent/, count: 0
    assert_select "[data-testid=notif-transcript-hint]", text: "2 voix à attribuer"
  end

  # ── Où elle mène ───────────────────────────────────────────────────────────

  test "suivre la notification ouvre la page de la réunion, et la marque lue au passage" do
    @transcript.mark_ready!(lines: lignes)
    notif = Notification.where(recipient: @depositor, kind: "transcript_ready").sole
    sign_in

    get open_notification_path(notif)
    assert_redirected_to schedule_entry_path(@recording)
    assert notif.reload.read?
  end

  # ── L'isolation ────────────────────────────────────────────────────────────

  test "le « Hey ! » d'un participant qui n'a pas déposé l'audio reste muet" do
    @transcript.mark_ready!(lines: lignes)
    sign_in(@other_one)
    hey!

    assert_select "*", text: /La transcription est prête/, count: 0
  end
end
