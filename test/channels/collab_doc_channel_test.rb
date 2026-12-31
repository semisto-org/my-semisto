require "test_helper"

# ISC-1437→1442 (2026-09-21) — LE CANAL DU DOCUMENT CO-ÉDITÉ. Le serveur relaie
# et persiste des charges opaques ; ce banc tient les deux frontières (lire =
# voir la page, écrire = pouvoir écrire le projet), le semis désigné UNE fois,
# la numérotation par document et la compaction qui ne perd rien.
class CollabDocChannelTest < ActionCable::Channel::TestCase
  tests CollabDocChannel

  setup do
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @stranger = User.create!(email_address: "dehors@example.com", password: "password123")
    @hub.memberships.create!(user: @stranger)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @participant ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 2.hours.from_now), title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    Current.user = @organizer
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 0)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 1, duration_minutes: 20)
    Current.user = nil
  end

  teardown { Current.user = nil }

  def b64(s) = Base64.strict_encode64(s)
  def subscribe_user(user, item = @budget)
    stub_connection current_user: user
    subscribe subject_type: "AgendaItem", subject_id: item.id
  end
  def flux = "collab_doc:#{CollabDoc.for!(@budget).id}"

  # ── ISC-1442 — les frontières ──────────────────────────────────────────────

  test "un membre du projet s'abonne et peut écrire ; l'accueil dit readonly: false" do
    subscribe_user @participant
    assert subscription.confirmed?
    init = transmissions.last
    assert_equal "init", init[:type]
    assert_equal false, init[:readonly]
    assert_nil init[:state]
    assert_equal [], init[:updates]
  end

  test "un membre du hub HORS projet lit en direct mais n'écrit pas : readonly, et ses mises à jour sont ignorées" do
    subscribe_user @stranger
    assert subscription.confirmed?
    assert_equal true, transmissions.last[:readonly]

    assert_no_changes -> { CollabUpdate.count } do
      perform :update, payload: b64("x"), client: "c1"
    end
    assert_no_changes -> { CollabDoc.for!(@budget).reload.state } do
      perform :snapshot, state: b64("s"), seq: 0
    end
  end

  test "un autre hub, une pause, un id forgé : rejet" do
    other = User.create!(email_address: "ailleurs@example.com", password: "password123")
    subscribe_user other
    assert subscription.rejected?

    subscribe_user @organizer, @pause
    assert subscription.rejected?

    stub_connection current_user: @organizer
    subscribe subject_type: "User", subject_id: @organizer.id
    assert subscription.rejected?
  end

  # ── ISC-1439 — le semis, une seule fois ────────────────────────────────────

  test "l'HTML existant est confié à UN semeur, le second ne sème pas" do
    AgendaNote.write!(agenda_item: @budget, user: @organizer, html: "<div>Trois cents plants</div>")

    subscribe_user @organizer
    init = transmissions.last
    assert_equal true, init[:seed]
    assert_includes init[:html], "Trois cents plants"

    subscribe_user @participant
    assert_equal false, transmissions.last[:seed]
    assert_not_nil CollabDoc.for!(@budget).seeded_at
  end

  test "un lecteur ne sème jamais, et un document non vide n'est plus à semer" do
    AgendaNote.write!(agenda_item: @budget, user: @organizer, html: "<div>déjà là</div>")
    subscribe_user @stranger
    assert_equal false, transmissions.last[:seed]

    CollabDoc.for!(@budget).append!("u1")
    subscribe_user @organizer
    assert_equal false, transmissions.last[:seed]
  end

  test "une note réécrite par une autre porte bien après le dernier co-édit est semée à nouveau" do
    doc = CollabDoc.for!(@budget)
    doc.append!("ancien")
    doc.update_columns(updated_at: 2.hours.ago)
    AgendaNote.write!(agenda_item: @budget, user: @participant, html: "<div>Notes du Semisto Day</div>")

    subscribe_user @organizer
    init = transmissions.last
    assert_equal true, init[:seed]
    assert_includes init[:html], "Notes du Semisto Day"
    assert_empty init[:updates]
    assert_equal 0, doc.reload.last_seq
    assert_equal 0, doc.updates.count
  end

  test "la copie HTML d'un co-édit récent ne remet pas le document à zéro" do
    doc = CollabDoc.for!(@budget)
    doc.append!("u1")
    AgendaNote.write!(agenda_item: @budget, user: @organizer, html: "<div>Copie du co-édit</div>")

    subscribe_user @participant
    init = transmissions.last
    assert_equal false, init[:seed]
    assert_equal 1, doc.reload.last_seq
  end

  # ── ISC-1440 — numérotation, rediffusion, compaction ───────────────────────

  test "une mise à jour est journalisée avec son seq et rediffusée à tous, émetteur compris" do
    subscribe_user @organizer
    assert_broadcasts(flux, 1) do
      perform :update, payload: b64("u1"), client: "c1"
    end
    doc = CollabDoc.for!(@budget)
    assert_equal [ [ 1, "u1", "c1" ] ], doc.updates.order(:seq).pluck(:seq, :payload, :client_id)
    assert_equal 1, doc.reload.last_seq
  end

  test "l'instantané compacte jusqu'au seq contigu et un nouvel abonné reçoit l'état + le reste" do
    subscribe_user @organizer
    5.times { |i| perform :update, payload: b64("u#{i + 1}"), client: "c1" }
    perform :snapshot, state: b64("ETAT"), seq: 3

    doc = CollabDoc.for!(@budget)
    assert_equal "ETAT", doc.state
    assert_equal 3, doc.state_seq
    assert_equal [ 4, 5 ], doc.updates.order(:seq).pluck(:seq)

    subscribe_user @participant
    init = transmissions.last
    assert_equal b64("ETAT"), init[:state]
    assert_equal [ [ 4, b64("u4"), "c1" ], [ 5, b64("u5"), "c1" ] ], init[:updates]
    assert_equal 5, init[:seq]
  end

  test "une charge qui n'est pas du base64 est ignorée sans lever" do
    subscribe_user @organizer
    assert_no_changes -> { CollabUpdate.count } do
      perform :update, payload: "pas du base64 !!", client: "c1"
    end
  end

  # ── Document (Bibliothèque) ────────────────────────────────────────────────

  test "un document de Bibliothèque s'abonne et sème son HTML" do
    assert LibraryAccess.active_member?(@organizer, @hub), "fixture users(:one) must be an active member of wallonie"
    library = Library.ensure_for!(@hub, creator: @organizer)
    parent = library.root_recording
    recording = Document.post!(parent, creator: @organizer, title: "Charte", body: "<p>Forêt comestible</p>", notify: "none")
    doc = recording.recordable

    stub_connection current_user: @organizer
    subscribe subject_type: "Document", subject_id: doc.id
    assert subscription.confirmed?
    init = transmissions.last
    assert_equal "init", init[:type]
    assert_equal false, init[:readonly]
    assert_equal true, init[:seed]
    assert_includes init[:html], "Forêt comestible"
  end

  test "un document de projet s'abonne quand le projet est écrivable" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @organizer).root_recording
    recording = Document.post!(vault, creator: @organizer, title: "Note projet", body: "<p>x</p>", notify: "none")
    stub_connection current_user: @organizer
    subscribe subject_type: "Document", subject_id: recording.recordable.id
    assert subscription.confirmed?
    assert_equal false, transmissions.last[:readonly]
  end
end
