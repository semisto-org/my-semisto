require "test_helper"

# #1112 (ISC-1031) — LA FIN D'UNE TRANSCRIPTION PRÉVIENT.
#
# Une transcription court des heures (2 h 30 pour 1 h 36 d'audio, mesuré en prod
# le 03/09) et rien n'en disait la fin : le déposant n'avait que la pastille de
# la page, donc y revenir dix fois ou l'oublier. Pire, le 03/09 celle de Michael
# a échoué DEUX fois en silence — il l'a découvert le lendemain matin.
#
# Ce banc tient les quatre décisions de l'issue, chacune par une probe qui
# COMPTE plutôt que de constater :
#   • les trois états terminaux notifient (`ready`, `failed`, `unavailable`) ;
#   • une seule fois — un état terminal reposé sur lui-même ne re-prévient pas ;
#   • le destinataire est le DÉPOSANT, et lui seul ;
#   • `deposer_json!` ne notifie rien : le geste est synchrone.
class MeetingTranscriptNotificationTest < ActiveSupport::TestCase
  setup do
    @deposant = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @deposant)
    [ @deposant, @autre ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @deposant).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @deposant, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @deposant.id, @autre.id ])
    @transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @deposant, status: "processing")
  end

  def lignes
    [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le goutte-à-goutte revient à 2 400 € posé." } ]
  end

  def notifications(kind) = Notification.where(recording: @recording, kind: kind)

  # ── Les trois états terminaux ──────────────────────────────────────────────

  test "une transcription PRÊTE prévient le déposant, une seule fois" do
    assert_difference -> { notifications("transcript_ready").count }, 1 do
      @transcript.mark_ready!(lines: lignes)
    end

    notif = notifications("transcript_ready").sole
    assert_equal @deposant, notif.recipient
    assert_nil notif.actor, "le serveur a fini de calculer : personne n'a agi"
    assert_equal @hub, notif.hub
  end

  test "une transcription qui RATE prévient aussi — c'est le cas le plus utile" do
    assert_difference -> { notifications("transcript_failed").count }, 1 do
      @transcript.mark_failed!(:ffmpeg_failed, "ffmpeg: Invalid data found when processing input")
    end

    assert_equal @deposant, notifications("transcript_failed").sole.recipient
  end

  test "chaque code d'échec prévient, et sa cause se traduit en français" do
    MeetingTranscript::FAILURE_CODES.each do |code|
      transcript = MeetingTranscript.create!(schedule_entry: entree_neuve, created_by: @deposant, status: "processing")

      assert_difference -> { Notification.where(kind: "transcript_failed").count }, 1, "aucune notification pour #{code}" do
        transcript.mark_failed!(code, "trace brute que personne ne doit lire")
      end

      sentence = I18n.t(transcript.failure_key)
      assert_not_includes sentence, "translation missing", "le code #{code} n'a pas de phrase"
      assert_not_includes sentence, "trace brute", "la trace ne doit jamais servir de libellé"
    end
  end

  test "la chaîne INDISPONIBLE prévient aussi : sans ça, l'audio dort sans que personne le sache" do
    assert_difference -> { notifications("transcript_unavailable").count }, 1 do
      @transcript.mark_unavailable!(detail: "whisper-cli, sherpa-onnx")
    end

    assert_equal @deposant, notifications("transcript_unavailable").sole.recipient
  end

  # ── Le contre-doublon ──────────────────────────────────────────────────────

  test "un état terminal reposé sur lui-même ne re-prévient pas" do
    @transcript.mark_failed!(:whisper_failed, "premier arrêt")

    assert_no_difference -> { Notification.where(recording: @recording).count } do
      @transcript.mark_failed!(:whisper_failed, "le ramasseur repasse")
    end
  end

  test "une relance qui aboutit prévient une deuxième fois — c'est une NOUVELLE fin" do
    @transcript.mark_failed!(:whisper_failed, "premier arrêt")
    @transcript.start_processing!

    assert_difference -> { notifications("transcript_ready").count }, 1 do
      @transcript.mark_ready!(lines: lignes)
    end
  end

  # ── Qui, et qui pas ────────────────────────────────────────────────────────

  test "personne d'autre que le déposant n'est prévenu — pas même les participants" do
    @transcript.mark_ready!(lines: lignes)

    assert_empty Notification.where(recipient: @autre, recording: @recording),
                 "un participant qui n'a pas déposé l'audio n'a rien demandé"
  end

  test "le déposant est prévenu même quand ce n'est pas lui qui a créé la réunion" do
    @transcript.destroy!
    transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @autre, status: "processing")
    transcript.mark_ready!(lines: lignes)

    assert_equal @autre, notifications("transcript_ready").sole.recipient
  end

  # ── Le dépôt synchrone (D8) ────────────────────────────────────────────────

  test "`deposer_json!` ne notifie PAS : le geste est synchrone, la personne est devant son écran" do
    @transcript.destroy!

    assert_no_difference -> { Notification.where(recording: @recording).count } do
      MeetingTranscript.deposer_json!(entry: @entry, by: @deposant, contenu: lignes.to_json)
    end
  end

  test "un dépôt d'audio ne notifie pas non plus : rien n'est fini, tout commence" do
    @transcript.destroy!

    assert_no_difference -> { Notification.where(recording: @recording).count } do
      MeetingTranscript.deposer_audio!(entry: @entry, by: @deposant, fichier: fichier_audio)
    end
  end

  private

  # Une réunion neuve par code d'échec : `mark_failed!` ne re-prévient pas sur le
  # même transcript (c'est justement la garde qu'on vérifie plus haut), donc
  # boucler sur un seul transcript ne prouverait rien à partir du deuxième tour.
  def entree_neuve
    rec = Recording.compose!(bucket: @project, creator: @deposant, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 3.days.ago), title: "Réunion #{SecureRandom.hex(3)}")
    rec.recordable
  end

  def fichier_audio
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
  end
end
