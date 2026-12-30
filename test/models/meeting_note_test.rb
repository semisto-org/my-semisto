require "test_helper"

# ISC-812 (T4 Réunions) — la note de réunion au MODÈLE : une note PAR PERSONNE
# (unicité scellée en base), et LA GARDE — seul l'AUTEUR écrit sa note, imposée
# ici et pas au contrôleur, pour que ni l'API polymorphe ni la console d'un
# écran tiers ne la contournent (règle spine, #876). La lecture, elle, n'est
# pas l'affaire de ce modèle : elle est bornée par le scoping des contrôleurs.
class MeetingNoteTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @auteur = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @auteur)
    [ @auteur, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @auteur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @auteur, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
  end

  teardown { Current.user = nil }

  # ── Une note par personne ───────────────────────────────────────────────────

  test "une seule note par (événement × personne) — la seconde est refusée" do
    Current.user = @auteur
    @entry.meeting_notes.create!(user: @auteur, body: "<div>Première</div>")

    duplicate = @entry.meeting_notes.new(user: @auteur, body: "<div>Seconde</div>")
    assert_not duplicate.valid?
    assert duplicate.errors[:user_id].any?
  end

  test "deux personnes différentes prennent chacune leur note sur le même événement" do
    Current.user = @auteur
    @entry.meeting_notes.create!(user: @auteur, body: "<div>Celle d'un</div>")
    Current.user = @lecteur
    @entry.meeting_notes.create!(user: @lecteur, body: "<div>Celle de deux</div>")

    assert_equal 2, @entry.meeting_notes.count
  end

  # ── La garde auteur, au modèle ──────────────────────────────────────────────

  test "seul l'auteur écrit sa note : créer ou modifier celle d'un autre lève NotAuthor" do
    # Créer la note d'un AUTRE (qui n'en a pas encore) : refusé par la garde,
    # pas par un accident d'unicité.
    Current.user = @lecteur
    assert_raises(MeetingNote::NotAuthor) { @entry.meeting_notes.create!(user: @auteur, body: "<div>Intrusion</div>") }

    Current.user = @auteur
    note = @entry.meeting_notes.create!(user: @auteur, body: "<div>Parcelle sud</div>")

    Current.user = @lecteur
    assert_raises(MeetingNote::NotAuthor) { note.update!(body: "<div>Réécrite par un autre</div>") }
    assert_raises(MeetingNote::NotAuthor) { note.destroy! }

    assert_equal "Parcelle sud", note.reload.body.to_plain_text.strip
  end

  test "hors requête (Current.user nul), la garde s'efface — contexte système" do
    Current.user = nil
    note = @entry.meeting_notes.create!(user: @auteur, body: "<div>Import</div>")
    note.update!(body: "<div>Corrigé par un job</div>")
    assert note.destroy
  end

  test "content? juge sur le texte brut — un div vide n'est pas du contenu" do
    Current.user = @auteur
    empty = @entry.meeting_notes.create!(user: @auteur, body: "<div></div>")
    assert_not empty.content?

    Current.user = @lecteur
    full = @entry.meeting_notes.create!(user: @lecteur, body: "<div>Le devis est arrivé.</div>")
    assert full.content?
  end

  # ── Le live (D6, record-level) ──────────────────────────────────────────────

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :notes ])

  test "la création diffuse la liste ET la modale ; la mise à jour, la liste ET le corps de la modale" do
    Current.user = @auteur
    note = nil
    assert_broadcasts flux, 2 do
      note = @entry.meeting_notes.create!(user: @auteur, body: "<div>Parcelle sud</div>")
    end

    assert_broadcasts flux, 2 do
      note.update!(body: "<div>Parcelle sud — devis reçu</div>")
    end
  end

  # ── ISC-1093 (#1173) — LA TRACE D'UN VIDAGE ─────────────────────────────────
  #
  # Le garde-fou qui empêche vit au navigateur (`autosave_guard.js`). Celui-ci
  # n'empêche RIEN — vider sa note reste un geste légitime — mais il laisse une
  # trace, pour qu'un cas résiduel se voie dans les logs de production au lieu de
  # disparaître comme le 2026-09-09.

  test "ISC-1093 — remplacer un corps NON VIDE par du vide laisse une trace dans les logs" do
    Current.user = @auteur
    note = @entry.meeting_notes.create!(user: @auteur, body: "<div>Le devis irrigation est valide.</div>")

    rows = capturer_les_logs { note.update!(body: "") }

    trace = rows.find { |l| l.include?("[MeetingNote] corps vidé") }
    assert_not_nil trace, "un vidage doit se voir dans les logs — c'est la trace qui a manqué"
    assert_includes trace, "note #{note.id}"
    assert_includes trace, "auteur #{@auteur.id}"
  end

  test "ISC-1093 — écrire du CONTENU, ou vider un corps déjà vide, ne journalise rien" do
    Current.user = @auteur
    note = @entry.meeting_notes.create!(user: @auteur, body: "<div>Un premier jet.</div>")

    assert_empty capturer_les_logs { note.update!(body: "<div>Un second jet.</div>") }
                   .grep(/corps vidé/)

    note.update!(body: "")
    assert_empty capturer_les_logs { note.update!(body: "<div><br></div>") }.grep(/corps vidé/)
  end

  # Le logger de Rails, dérouté le temps d'un bloc — aucune dépendance à la
  # configuration de log de l'environnement de test.
  def capturer_les_logs
    buffer = StringIO.new
    before = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(buffer)
    yield
    buffer.string.lines
  ensure
    Rails.logger = before
  end
end
