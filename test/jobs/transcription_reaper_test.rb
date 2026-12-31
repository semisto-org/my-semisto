require "test_helper"

# #1092 — UN WORKER TUÉ NE LAISSE PLUS UN TRANSCRIPT « EN COURS » POUR TOUJOURS.
#
# Mesuré en prod le 2026-09-03 : transcription en file à 22 h 30, déploiement
# Coolify, conteneur remplacé, processus mort — `status=processing code=nil
# lignes=0`, définitivement. Aucun `rescue` ne tourne dans un processus tué par
# signal : personne ne pose l'état terminal, il faut le poser de l'extérieur.
#
# Ce banc gèle la règle du ramassage, et surtout ce qui la sépare d'une faux
# aveugle : un travail LÉGITIMEMENT long (une journée d'équipe de 5 h 30 depuis
# #1111) ne doit jamais être fauché. La file Solid Queue est interrogée pour de
# vrai — vraies tables, vraies lignes, base `queue` du répertoire de travail —
# parce qu'une file doublée ne prouverait rien de ce qu'elle sait d'un job mort.
class TranscriptionReaperTest < ActiveSupport::TestCase
  setup do
    @first_one = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    @project.project_memberships.create!(user: @first_one)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording

    # La vraie file, pas l'adaptateur de test : ce banc regarde ce que Solid
    # Queue ÉCRIT, donc il lui faut de vraies lignes.
    @adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
  end

  teardown { ActiveJob::Base.queue_adapter = @adapter }

  # ── Le plafond, dérivé du fichier ───────────────────────────────────────────

  test "le plafond se dérive de la durée de l'audio, jamais d'une constante unique" do
    transcript = in_progress!(duration: nil)
    assert_equal 30 * 60, transcript.processing_allowance,
      "sans durée connue (avant le plan de coupe), le socle est toute l'allocation"

    transcript.update!(duration_seconds: 600)
    assert_equal 3_600, transcript.processing_allowance, "10 min d'audio → 1 h"

    transcript.update!(duration_seconds: 5_760)
    assert_equal 19_080, transcript.processing_allowance, "1 h 36 → 5 h 18"

    transcript.update!(duration_seconds: 19_800)
    assert_equal 61_200, transcript.processing_allowance, "5 h 30 (Semisto Day) → 17 h"
  end

  # ── Les trois cas qui décident ──────────────────────────────────────────────

  test "un transcript en cours depuis plus que son plafond, sans job vivant, devient un échec NOMMÉ" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    transcript.slice_done!(0, segments: [], turns: [], embeddings: {}, seconds: 900)

    assert_equal [ transcript ], Transcription::Watchdog.balayer!

    transcript.reload
    assert transcript.failed?, "l'état terminal est enfin posé"
    assert_equal "worker_lost", transcript.error_code
    assert_includes transcript.error_detail, "Aucun job vivant"
    assert transcript.audio.attached?, "l'enregistrement reste là — relancer suffira"
    assert_equal 1, transcript.slices_done_count, "les tranches acquises survivent (ISC-1029)"
  end

  test "un transcript en cours depuis moins que son plafond n'est pas touché" do
    transcript = in_progress!(duration: 19_800, since: 6.hours.ago)

    assert_empty Transcription::Watchdog.balayer!
    assert transcript.reload.processing?, "6 h sur un plafond de 17 h : c'est long, pas mort"
  end

  test "un transcript périmé dont le job est VIVANT n'est pas touché" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    TranscriptionJob.perform_later(transcript.id)

    assert transcript.processing_overdue?, "l'horloge, seule, le condamnerait"
    assert_empty Transcription::Watchdog.balayer!, "mais la file le porte encore"
    assert transcript.reload.processing?
  end

  test "un transcript dont Solid Queue a CONSTATÉ la mort du job n'attend pas le plafond" do
    transcript = in_progress!(duration: 19_800, since: 2.minutes.ago)
    job = enqueue!(transcript)
    kill_worker!(job)

    assert_not transcript.processing_overdue?, "deux minutes sur un plafond de 17 h"
    assert_equal [ transcript ], Transcription::Watchdog.balayer!,
      "la file a dit que ce job ne reviendrait pas : inutile d'attendre 17 h"
    assert_equal "worker_lost", transcript.reload.error_code
  end

  # ── La serrure, mesurée sur l'état réel de la table ─────────────────────────

  test "Solid Queue relâche lui-même la serrure quand il élague un processus mort" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    job = enqueue!(transcript)
    key = Transcription::Watchdog.lock_key

    assert_equal 0, SolidQueue::Semaphore.find_by(key: key).value, "la serrure est PRISE pendant le travail"

    kill_worker!(job)

    assert_equal 1, SolidQueue::Semaphore.find_by(key: key).value,
      "élaguer le processus rend la serrure (Process#prune → ClaimedExecution#failed_with → unblock_next_blocked_job)"
    assert job.reload.failed_execution.present?, "et le job porte une FailedExecution, il ne repartira pas seul"
    assert_nil SolidQueue::ClaimedExecution.find_by(job_id: job.id)
  end

  test "une serrure restée prise sans aucun job vivant est relâchée par le balayage" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    key = Transcription::Watchdog.lock_key
    SolidQueue::Semaphore.create!(key: key, value: 0, expires_at: 12.hours.from_now)

    Transcription::Watchdog.balayer!

    assert_nil SolidQueue::Semaphore.find_by(key: key),
      "plus personne pour la rendre : elle bloquerait douze heures de transcriptions"
    assert transcript.reload.failed?
  end

  test "une serrure prise par un travail VIVANT n'est jamais relâchée" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    enqueue!(transcript)
    key = Transcription::Watchdog.lock_key

    Transcription::Watchdog.balayer!

    assert_equal 0, SolidQueue::Semaphore.find_by(key: key).value, "la serrure appartient au travail en cours"
  end

  # ── Le job récurrent ────────────────────────────────────────────────────────

  test "le balayage vit sur la queue par défaut, jamais derrière la serrure qu'il surveille" do
    assert_equal "default", TranscriptionReaperJob.new.queue_name
    assert_nil TranscriptionReaperJob.concurrency_limit
  end

  test "le job récurrent ramasse" do
    transcript = in_progress!(duration: 600, since: 10.hours.ago)
    TranscriptionReaperJob.perform_now
    assert_equal "worker_lost", transcript.reload.error_code
  end

  private

  # Un transcript EN COURS depuis `since`, avec son audio attaché — l'état
  # exact du transcript 2 de la réunion 8395 le 03/09.
  def in_progress!(duration:, since: Time.current)
    recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Réunion #{SecureRandom.hex(3)}")
    transcript = MeetingTranscript.drop_audio!(
      entry: recording.recordable, by: @first_one,
      file: Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
    )
    transcript.start_processing!
    transcript.update!(processing_started_at: since, duration_seconds: duration)
    transcript
  end

  def enqueue!(transcript)
    TranscriptionJob.perform_later(transcript.id)
    SolidQueue::Job.order(:id).last
  end

  # Le SIGKILL du 03/09, rejoué sur les tables : le worker a réclamé le job,
  # puis son conteneur a disparu — plus de battement. C'est le superviseur du
  # conteneur SUIVANT qui l'élague (`SolidQueue.process_alive_threshold`).
  def kill_worker!(job)
    process = SolidQueue::Process.register(kind: "Worker", pid: 4242, name: "worker-mort", metadata: {})
    job.ready_execution&.destroy!
    SolidQueue::ClaimedExecution.create!(job: job, process: process)
    process.update!(last_heartbeat_at: (SolidQueue.process_alive_threshold + 1.minute).ago)

    assert_includes SolidQueue::Process.prunable, process, "un processus sans battement est élaguable"
    process.prune
  end
end
