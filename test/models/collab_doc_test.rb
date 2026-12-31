require "test_helper"

# ISC-1439/1440 (2026-09-21) — le document co-édité, côté modèle : le seq par
# document sous verrou, l'instantané qui n'avance que vers l'avant, le semeur
# désigné une fois (avec délai de grâce).
class CollabDocTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 2.hours.from_now), title: "Réunion")
    @item = @recording.recordable.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    @doc = CollabDoc.for!(@item)
  end

  test "for! est idempotent : un document par sujet" do
    assert_equal @doc, CollabDoc.for!(@item)
    assert_equal 1, CollabDoc.where(subject: @item).count
  end

  test "append! numérote sans trou et fait avancer last_seq" do
    a = @doc.append!("a", client_id: "x")
    b = @doc.append!("b")
    assert_equal [ 1, 2 ], [ a.seq, b.seq ]
    assert_equal 2, @doc.reload.last_seq
    assert_equal({ state: nil, updates: [ [ 1, "a", "x" ], [ 2, "b", nil ] ], seq: 2 }, @doc.bootstrap)
  end

  test "snapshot! ne recule jamais et ne dépasse jamais le journal" do
    3.times { |i| @doc.append!("u#{i}") }
    assert @doc.snapshot!("S2", 2)
    assert_equal [ 3 ], @doc.updates.pluck(:seq)

    assert_not @doc.snapshot!("S1", 1), "un instantané en retard est refusé"
    assert_equal "S2", @doc.reload.state
    assert_not @doc.snapshot!("S9", 9), "un seq au-delà du journal est refusé"
    assert @doc.snapshot!("S3", 3)
    assert_equal [], @doc.updates.pluck(:seq)
    assert_equal({ state: "S3", updates: [], seq: 3 }, @doc.bootstrap)
  end

  test "claim_seed! désigne un seul semeur, puis rouvre après le délai de grâce" do
    assert @doc.empty?
    assert @doc.claim_seed!
    assert_not @doc.claim_seed!, "le second demandeur ne sème pas"

    travel(CollabDoc::SEED_GRACE + 1.second) do
      assert @doc.claim_seed!, "un semeur qui n'a rien semé laisse la place"
    end

    @doc.append!("semé")
    assert_not @doc.reload.empty?
    assert_not @doc.claim_seed!, "un document non vide n'est plus à semer"
  end
end
