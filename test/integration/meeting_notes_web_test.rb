require "test_helper"

# ISC-812 (T4 Réunions) — les notes par l'ÉCRAN : ma note se crée à la première
# écriture (autosave, 204), chaque sauvegarde DIFFUSE la liste et le corps de
# la modale chez tous les abonnés (D6, record-level — un abonnement Turbo vaut
# pour le document entier, `assert_broadcasts` compte ce que les autres
# reçoivent), et la page rend mon éditeur + les prises de notes des autres en
# lecture avec leur modale.
class MeetingNotesWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :notes ])

  def connected(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def note_of(user, body)
    Current.user = user
    note = @entry.meeting_notes.create!(user: user, body: body)
    Current.user = nil
    note
  end

  # ── L'autosave crée puis réécrit, et chaque sauvegarde diffuse ─────────────

  test "ma note naît à la première écriture (204) et chaque sauvegarde diffuse liste + modale" do
    connected(@first_one)

    assert_difference -> { MeetingNote.count }, 1 do
      assert_broadcasts flux, 2 do
        patch schedule_entry_meeting_note_path(@recording),
              params: { meeting_note: { body: "<div>Parcelle sud — le devis est arrivé.</div>" } }
      end
    end
    assert_response :no_content
    note = @entry.meeting_notes.find_by!(user: @first_one)
    assert_equal "Parcelle sud — le devis est arrivé.", note.body.to_plain_text.strip

    # Seconde sauvegarde : pas de nouvelle ligne — la note est réécrite, et la
    # liste + le corps de SA modale repartent chez tous les abonnés.
    assert_no_difference -> { MeetingNote.count } do
      assert_broadcasts flux, 2 do
        patch schedule_entry_meeting_note_path(@recording),
              params: { meeting_note: { body: "<div>Parcelle sud — second devis à demander à Ciney.</div>" } }
      end
    end
    assert_response :no_content
    assert_equal "Parcelle sud — second devis à demander à Ciney.", note.reload.body.to_plain_text.strip
  end

  # ── L'écran : mon éditeur, les autres en lecture + modale ──────────────────

  # ── ISC-1047→1049 (#1162) — IMPORTER SES NOTES DEPUIS WORD ─────────────────

  def docx(name = "notes-reunion-word.docx", type: WordImport::CONTENT_TYPE)
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files", name), type)
  end

  test "l'import crée ma note, diffuse comme l'autosave, et renvoie l'éditeur rempli" do
    connected(@first_one)

    assert_difference -> { MeetingNote.count }, 1 do
      # Mêmes deux diffusions que l'autosave : la liste + la modale appendue.
      assert_broadcasts flux, 2 do
        post import_schedule_entry_meeting_note_path(@recording), params: { file: docx },
             headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end
    end
    assert_response :success

    note = @entry.meeting_notes.find_by!(user: @first_one)
    expected = Rails.root.join("test/fixtures/files/notes-reunion-word.expected.html").read
    assert_equal expected, note.body.body.to_html

    # La réponse remplace MON wrapper (l'éditeur se remplit, la modale se ferme
    # avec lui) et accuse réception, avertissement compris.
    assert_match "turbo-stream", response.media_type
    assert_match ActionView::RecordIdentifier.dom_id(@entry, :meeting_note_mine), response.body
    assert_match "meeting-note-mine", response.body
    assert_match "Importé depuis notes-reunion-word.docx, enregistré", response.body
    assert_match "1 image ignorée", response.body
  end

  test "append recolle à la suite, replace écrase — et append ne colle pas deux vides" do
    connected(@first_one)
    note = note_of(@first_one, "<p>Déjà écrit à la main.</p><p></p>")

    post import_schedule_entry_meeting_note_path(@recording), params: { file: docx, mode: "append" },
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    body = note.reload.body.body.to_html
    assert body.start_with?("<p>Déjà écrit à la main.</p><h2>Réunion du 8 septembre</h2>"),
           "l'ajout devait suivre l'existant sans trou : #{body[0, 120]}"

    post import_schedule_entry_meeting_note_path(@recording), params: { file: docx, mode: "replace" },
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    expected = Rails.root.join("test/fixtures/files/notes-reunion-word.expected.html").read
    assert_equal expected, note.reload.body.body.to_html
    assert_equal 1, @entry.meeting_notes.where(user: @first_one).count
  end

  test "chaque refus répond DANS la modale et ne touche pas à la note" do
    connected(@first_one)
    note = note_of(@first_one, "<p>Intacte.</p>")
    before = note.body.body.to_html

    refusal = [
      [ "Choisis un fichier Word (.docx).", {} ],
      [ "Enregistrer sous", { file: docx("notes-reunion.html", type: "text/html") } ],
      [ "pas pu être lu", { file: docx("notes-reunion.html") } ]
    ]

    refusal.each do |message, params|
      assert_no_difference -> { MeetingNote.count } do
        post import_schedule_entry_meeting_note_path(@recording), params: params,
             headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end
      assert_response :unprocessable_entity
      assert_match "meeting-note-import-error", response.body
      assert_match message, response.body
      # La zone remplacée est celle de la modale, PAS l'éditeur.
      assert_no_match(/meeting-note-editor/, response.body)
      assert_equal before, note.reload.body.body.to_html
    end
  end

  test "un fichier trop lourd est refusé par son poids, avant d'être lu" do
    connected(@first_one)
    # La taille est stubbée plutôt que commiter 10 Mo de fixture : c'est la
    # RÈGLE qu'on teste, et elle vit dans `WordImport.taille`.
    stub_singleton(WordImport, :taille, ->(_file) { WordImport::MAX_BYTES + 1 }) do
      post import_schedule_entry_meeting_note_path(@recording), params: { file: docx },
           headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end
    assert_response :unprocessable_entity
    assert_match "10 Mo", response.body
    assert_equal 0, MeetingNote.count
  end

  test "sans JS, l'import retombe sur une redirection avec flash" do
    connected(@first_one)
    post import_schedule_entry_meeting_note_path(@recording), params: { file: docx }
    assert_redirected_to schedule_entry_path(@recording)
    assert_match "Importé depuis", flash[:notice]

    post import_schedule_entry_meeting_note_path(@recording), params: {}
    assert_redirected_to schedule_entry_path(@recording)
    assert_match "Choisis un fichier Word", flash[:alert]
  end

  # #1170 — LA FRONTIÈRE A CHANGÉ DE NATURE. Elle était « tu ne vois pas » ; depuis
  # le 2026-09-09 elle est « tu ne peux pas écrire » : la page de l'événement se
  # LIT par tout membre du hub, et l'IMPORT, lui, est refusé au modèle
  # (`MeetingNote` inclut `ProjectWriteGuarded`) — 403, jamais 404. Ce qui n'a
  # pas bougé : un événement d'un AUTRE hub reste invisible (ISC-4).
  test "qui ne peut pas écrire l'événement n'importe rien (403)" do
    foreign = User.create!(email_address: "ailleurs-import@example.com", password: "password",
                            full_name: "Ailleurs Import")
    Membership.create!(user: foreign, hub: @hub, role: "member")
    @project.update!(access: "invite_only")

    connected(foreign)
    post import_schedule_entry_meeting_note_path(@recording), params: { file: docx }
    assert_response :forbidden
    assert_equal 0, MeetingNote.count
  end

  test "un import n'écrit JAMAIS que la note de celui qui importe" do
    two_one = note_of(@second_one, "<p>La note de deux, intacte.</p>")

    connected(@first_one)
    post import_schedule_entry_meeting_note_path(@recording), params: { file: docx },
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success

    assert_equal "<p>La note de deux, intacte.</p>", two_one.reload.body.body.to_html
    assert_equal 2, @entry.meeting_notes.count
    mine = @entry.meeting_notes.find_by!(user: @first_one)
    assert_includes mine.body.body.to_html, "<h2>Réunion du 8 septembre</h2>"
  end
end
