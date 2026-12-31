require "test_helper"

# Docs & Files (ISC-1293→1301, #1259) — LE MODÈLE de la transcription d'un
# fichier : ce qu'il refuse, où il pose le document, et ce qu'il prévient.
#
# Rien ici ne lance un binaire : la chaîne n'est pas installée sur la machine de
# test (décision d'architecture T7) et c'est justement ce que les tests du job
# éprouvent. Ici, `mark_ready!` est appelé avec des lignes fixes — la seule
# façon de prouver la FORME du document sans dépendre de ce que whisper aurait
# reconnu.
class UploadTranscriptionTest < ActiveSupport::TestCase
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @first_one).root_recording
    @recording = deposer("voice-note.webm")
    @upload = @recording.recordable
  end

  teardown { Current.user = nil }

  # ── ISC-1293 — À QUOI L'ACTION S'OFFRE ──────────────────────────────────────

  test "un fichier audio se transcrit ; une image et un PDF, non" do
    assert @upload.transcribable_media?
    assert_not deposer("avatar.png").recordable.transcribable_media?
    assert_not deposer("document.pdf").recordable.transcribable_media?
  end

  # Ce que le prédicat lit N'EST PAS le type déclaré par le navigateur :
  # ActiveStorage ré-identifie chaque blob au dépôt. Le test mesure donc le type
  # RÉELLEMENT écrit en base pour un mémo vocal tel qu'un navigateur le poste —
  # `audio/webm` déclaré, `video/webm` retenu — et vérifie que l'action s'offre
  # quand même. Sans cette mesure, on croirait tester `audio/*` alors qu'on
  # teste `video/*`.
  test "un mémo vocal .webm, déclaré audio/webm, est rangé video/webm — et reste transcriptible" do
    memo = drop_with_type("voice-note.webm", "audio/webm")

    assert_equal "video/webm", memo.recordable.file.blob.content_type
    assert memo.recordable.transcribable_media?
  end

  test "les familles audio/ et video/ passent toutes les deux" do
    %w[audio/mpeg audio/mp4 video/mp4 video/quicktime].each do |type|
      forcer_type!(@upload, type)
      assert @upload.transcribable_media?, "#{type} devrait être transcriptible"
    end

    %w[image/png application/pdf text/plain].each do |type|
      forcer_type!(@upload, type)
      assert_not @upload.transcribable_media?, "#{type} n'a rien à transcrire"
    end
  end

  # ── ISC-1294/1295 — LE LANCEMENT, ET LE REFUS DU DOUBLE ENFILAGE ───────────

  test "lancer! crée une transcription en attente, attribuée à qui a cliqué" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @second_one)

    assert transcription.pending?
    assert_equal @second_one, transcription.created_by
    assert_equal @upload, transcription.upload
    assert transcription.audio.attached?, "le pipeline lit le fichier du coffre, pas une seconde copie"
  end

  test "un second lancement pendant que ça tourne est REFUSÉ, nommément — jamais un second job" do
    UploadTranscription.launch!(upload: @upload, by: @first_one)

    assert_raises(UploadTranscription::Processing) { UploadTranscription.launch!(upload: @upload, by: @first_one) }
    assert_equal 1, @upload.transcriptions.count

    # Et le refus tient aussi pendant `processing`, pas seulement pendant
    # `pending` : c'est LÀ que le doublon coûterait le plus cher.
    @upload.transcriptions.first.start_processing!
    assert_raises(UploadTranscription::Processing) { UploadTranscription.launch!(upload: @upload, by: @first_one) }
    assert_equal 1, @upload.transcriptions.count
  end

  test "lancer! refuse un fichier qui n'a pas de piste sonore" do
    pdf = deposer("document.pdf").recordable
    assert_raises(UploadTranscription::NotTranscribable) { UploadTranscription.launch!(upload: pdf, by: @first_one) }
  end

  # ── ISC-1294 — LA GARDE EST AU MODÈLE, PAS AU CONTRÔLEUR ──────────────────

  test "un non-membre du projet se voit refuser AU MODÈLE" do
    foreign = User.create!(first_name: "Yann", last_name: "Dupuis", email_address: "yann-#{SecureRandom.hex(4)}@example.com",
                            password: "motdepasse", kind: "human")
    @hub.memberships.create!(user: foreign, role: "member")

    Current.user = foreign
    assert_raises(Project::ReadOnlyAccess) { UploadTranscription.launch!(upload: @upload, by: foreign) }
    assert_equal 0, @upload.transcriptions.count
  end

  test "un membre du projet, lui, passe" do
    Current.user = @second_one
    assert_difference -> { UploadTranscription.count }, 1 do
      UploadTranscription.launch!(upload: @upload, by: @second_one)
    end
  end

  # ── ISC-1296 — LE DOCUMENT, AU BON ENDROIT ────────────────────────────────

  test "le document naît dans le MÊME dossier que le fichier" do
    folder = Recording.compose!(bucket: @project, creator: @first_one, parent: @vault,
                                 recordable: Vault.new, title: "Interviews")
    range = deposer("voice-note.webm", parent: folder)
    transcription = UploadTranscription.launch!(upload: range.recordable, by: @first_one)

    transcription.mark_ready!(lines: [ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ])

    doc = transcription.reload.document
    assert doc.present?, "le document est le produit de la transcription"
    assert_equal folder, doc.recording.parent
    assert_equal @project, doc.recording.bucket
  end

  test "à la racine du coffre, le document naît à la racine du coffre" do
    transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ])
    assert_equal @vault, transcription.document.recording.parent
  end

  test "le titre du document reprend celui du fichier, et son auteur est la personne qui a cliqué" do
    transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ], by: @second_one)

    assert_equal "Transcription : voice-note.webm", transcription.document.recording.title
    assert_equal @second_one, transcription.document.recording.creator
  end

  # ── ISC-1297 — UN RECORDABLE ORDINAIRE, DONC TOUTE LA SPINE ───────────────

  test "le document est un recordable ordinaire : il hérite de la spine sans code dédié" do
    transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ])
    recording = transcription.document.recording

    assert_equal "Document", recording.recordable_type
    assert recording.subscribed?(transcription.created_by), "l'auteur suit ce qu'il vient de produire"
    assert Event.exists?(target: recording, action: "created", actor: transcription.created_by),
           "la création apparaît dans l'activité du projet, au nom de la personne qui a cliqué"
    # La spine, pas une copie : un commentaire s'y pose comme ailleurs.
    assert_respond_to recording, :comments
  end

  # ── ISC-1296/D1 — LES VOIX, PRÉFIXÉES SEULEMENT S'IL Y EN A PLUSIEURS ─────

  test "plus d'une voix : un paragraphe par tour, préfixé « Voix N : » dans l'ordre d'apparition" do
    transcription = ready_with([
      { "speaker" => "SPEAKER_01", "text" => "On commence par la planche nord." },
      { "speaker" => "SPEAKER_00", "text" => "D'accord." },
      { "speaker" => "SPEAKER_01", "text" => "Ensuite le verger." }
    ])

    body = transcription.document.body.to_s
    assert_includes body, "<strong>Voix 1 :</strong> On commence par la planche nord."
    assert_includes body, "<strong>Voix 2 :</strong> D'accord."
    assert_includes body, "<strong>Voix 1 :</strong> Ensuite le verger."
  end

  test "une seule voix : des paragraphes, sans le moindre préfixe" do
    transcription = ready_with([
      { "speaker" => "SPEAKER_00", "text" => "Note pour demain." },
      { "speaker" => "SPEAKER_00", "text" => "Racheter du compost." }
    ])

    body = transcription.document.body.to_s
    assert_not_includes body, "Voix 1"
    assert_includes body, "Note pour demain."
    assert_includes body, "Racheter du compost."
  end

  test "la première ligne dit d'où vient le texte et ramène au fichier" do
    transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ])

    body = transcription.document.body.to_s
    assert_includes body, "Transcrit automatiquement depuis"
    assert_includes body, upload_api_path(@recording)
    assert_includes body, "voice-note.webm"
  end

  test "le texte du fichier est ÉCHAPPÉ : un nom de fichier est une donnée, pas du HTML" do
    @recording.update!(title: "<script>alert(1)</script>.m4a")
    transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "<b>gras ?</b>" } ])

    body = transcription.document.body.to_s
    assert_not_includes body, "<script>"
    assert_not_includes body, "<b>gras ?</b>"
  end

  # ── ISC-1298 — LA FIN PRÉVIENT CELUI QUI ATTEND, UNE FOIS ─────────────────

  test "prête : une notification SANS acteur, à la seule personne qui a cliqué, et elle mène au DOCUMENT" do
    transcription = nil
    assert_difference -> { Notification.where(kind: "upload_transcript_ready").count }, 1 do
      transcription = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Bonjour." } ], by: @second_one)
    end

    notif = Notification.where(kind: "upload_transcript_ready").sole
    assert_equal @second_one, notif.recipient
    assert_nil notif.actor, "le serveur a fini de calculer : ce n'est l'acte de personne"
    assert_equal transcription.document.recording, notif.recording, "la ligne mène au document produit"
  end

  test "échec et indisponibilité préviennent aussi, et pointent le FICHIER (c'est là qu'on relance)" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)

    assert_difference -> { Notification.where(kind: "upload_transcript_failed").count }, 1 do
      transcription.mark_failed!(:whisper_failed, "sortie brute")
    end
    assert_equal @recording, Notification.where(kind: "upload_transcript_failed").sole.recording

    other = deposer("voice-note.webm")
    second = UploadTranscription.launch!(upload: other.recordable, by: @first_one)
    assert_difference -> { Notification.where(kind: "upload_transcript_unavailable").count }, 1 do
      second.mark_unavailable!(detail: "whisper-cli")
    end
    assert_equal other, Notification.where(kind: "upload_transcript_unavailable").sole.recording
  end

  test "un état terminal reposé sur lui-même ne re-prévient pas" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)
    transcription.mark_failed!(:whisper_failed)

    assert_no_difference -> { Notification.where(kind: "upload_transcript_failed").count } do
      transcription.mark_failed!(:whisper_failed)
    end
  end

  # ── ISC-1298 — CHAQUE CODE D'ÉCHEC A SA PHRASE, JAMAIS UNE TRACE NUE ──────

  test "chaque code d'échec rend une phrase française, et un code inconnu retombe sur le générique" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)

    Transcribable::FAILURE_CODES.each do |code|
      transcription.update_columns(error_code: code)
      sentence = I18n.t(transcription.failure_key, locale: :fr)
      assert_not sentence.start_with?("translation missing"), "le code #{code} n'a pas de phrase"
      # Le repli des réunions (« dépose un transcript déjà fait ») n'a AUCUN
      # sens ici : un fichier audio n'a pas cette porte.
      assert_not_includes sentence, "transcript déjà fait"
    end

    transcription.update_columns(error_code: "quelque_chose_de_neuf")
    assert_equal "upload_transcription.echec.inconnu", transcription.failure_key
    assert_not I18n.t(transcription.failure_key, locale: :fr).start_with?("translation missing")
  end

  # ── ISC-1299/1300 — RELANCER, RETRANSCRIRE ───────────────────────────────

  test "relancer! repart de l'acquis : le travail par tranches n'est PAS remis à zéro" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)
    transcription.plan_slices!([ { "index" => 0, "start" => 0, "end" => 10 },
                                 { "index" => 1, "start" => 10, "end" => 20 } ], duration_seconds: 20)
    transcription.slice_done!(0, segments: [], turns: [], embeddings: {}, seconds: 3)
    transcription.mark_failed!(:worker_lost)

    transcription.remind!

    assert transcription.pending?
    assert_nil transcription.error_code
    assert_equal 2, transcription.slices_total
    assert transcription.slice_done?(0), "la tranche acquise reste acquise — on ne rejoue pas ce qui est fait"
    assert_not transcription.slice_done?(1)
  end

  test "retranscrire crée un SECOND document et ne touche pas au premier (D4)" do
    first = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Première passe." } ])
    second = ready_with([ { "speaker" => "SPEAKER_00", "text" => "Seconde passe." } ])

    assert_not_equal first.document_id, second.document_id
    assert_equal 2, @upload.transcriptions.count
    assert_equal [ second.id, first.id ], @upload.transcriptions.reload.map(&:id),
                 "la plus récente d'abord"
    assert_includes first.reload.document.body.to_s, "Première passe."
  end

  # ── ISC-1301 — LE PLAFOND, CELUI DES RÉUNIONS ────────────────────────────

  test "le plafond de traitement est mot pour mot celui des réunions" do
    transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)
    transcription.start_processing!
    transcription.update!(duration_seconds: 600)

    assert_equal MeetingTranscript::PROCESSING_FLOOR_SECONDS, UploadTranscription::PROCESSING_FLOOR_SECONDS
    assert_equal MeetingTranscript::PROCESSING_FACTOR, UploadTranscription::PROCESSING_FACTOR
    assert_equal (30 * 60) + (3.0 * 600), transcription.processing_allowance
    assert_not transcription.processing_overdue?
    assert transcription.processing_overdue?(Time.current + 4.hours)
  end

  # ── Isolation hub ────────────────────────────────────────────────────────

  test "une transcription ne franchit jamais la frontière du hub : elle suit son fichier" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @first_one)
    elsewhere.project_memberships.create!(user: @first_one)
    vault = elsewhere.install_tool!(kind: "vault", name: "Docs", creator: @first_one).root_recording
    file = Recording.compose!(bucket: elsewhere, creator: @first_one, parent: vault,
                                 recordable: Upload.new, title: "ailleurs.m4a")
    file.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/voice-note.webm")),
                                   filename: "ailleurs.webm")

    transcription = UploadTranscription.launch!(upload: file.recordable, by: @first_one)
    transcription.mark_ready!(lines: [ { "speaker" => "SPEAKER_00", "text" => "Hola." } ])

    assert_equal hubs(:catalunya), transcription.document.recording.bucket.hub
    assert_not_equal @hub, transcription.document.recording.bucket.hub
  end

  private

    # Le VRAI fichier, avec son vrai contenu : ActiveStorage ré-identifie le
    # blob de toute façon, si bien qu'un type déclaré à côté du contenu ne
    # prouverait rien. Quand un test a besoin d'un type précis (mp3, mp4…), il
    # le pose avec `forcer_type!` — ce que le prédicat lit est le type EN BASE.
    def deposer(filename, parent: nil)
      recording = Recording.compose!(bucket: @project, creator: @first_one, parent: parent || @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)), filename: filename)
      recording
    end

    # Avec un type DÉCLARÉ, comme le fait un navigateur. Marcel arbitre entre le
    # déclaré, le nom et les octets — et c'est son verdict qui part en base.
    def drop_with_type(filename, content_type)
      recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)),
        filename: filename, content_type: content_type)
      recording
    end

    def forcer_type!(upload, type)
      upload.file.blob.update_columns(content_type: type)
      upload.file.reload
    end

    def ready_with(rows, by: @first_one)
      transcription = UploadTranscription.launch!(upload: @upload, by: by)
      transcription.mark_ready!(lines: rows)
      transcription.reload
    end

    def upload_api_path(recording) = Rails.application.routes.url_helpers.upload_path(recording)
end
