require "test_helper"

# #822 — le journal de consultation ne grossit pas indéfiniment.
#
# La borne est PAR PERSONNE : purger celui d'Alice ne doit pas entamer celui de
# Bob. Et la coupe se fait sur une LISTE D'IDS, pas sur un seuil temporel — deux
# visites au même horodatage à la frontière doivent être départagées, pas
# emportées (ou gardées) ensemble.
class RecordingVisitsPurgeJobTest < ActiveJob::TestCase
  setup do
    @hub = hubs(:wallonie)
    @alice = users(:one)
    @bob = users(:two)
    @project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle",
                              access: "all_access", creator: @alice)
    @docs = @project.install_tool!(kind: "vault", name: "Docs", creator: @alice).root_recording
  end

  def recording(title)
    Recording.compose!(bucket: @project, creator: @alice, parent: @docs,
                       recordable: Document.new, title: title)
  end

  test "chaque personne garde ses GARDE dernières visites, et pas celles des autres" do
    surplus = 5
    items = Array.new(RecordingVisit::GUARD + surplus) { |i| recording("Doc #{i}") }
    items.each_with_index do |r, i|
      RecordingVisit.create!(user: @alice, recording: r, visited_at: i.minutes.ago)
    end
    RecordingVisit.create!(user: @bob, recording: items.first, visited_at: 1.day.ago)

    assert_difference "RecordingVisit.where(user: @alice).count", -surplus do
      assert_no_difference "RecordingVisit.where(user: @bob).count" do
        RecordingVisitsPurgeJob.perform_now
      end
    end
  end

  test "garde les PLUS RÉCENTES, pas les plus anciennes" do
    old = recording("Vieux plan")
    fresh = recording("Plan du jour")
    RecordingVisit.create!(user: @alice, recording: old, visited_at: 10.days.ago)
    RecordingVisit.create!(user: @alice, recording: fresh, visited_at: 1.minute.ago)

    RecordingVisit.prune!(keep: 1)

    remaining = RecordingVisit.where(user: @alice).pluck(:recording_id)
    assert_equal [ fresh.id ], remaining
  end

  test "des horodatages identiques à la frontière sont départagés, pas emportés ensemble" do
    instant = 1.hour.ago
    three = Array.new(3) { |i| recording("Ex aequo #{i}") }
    three.each { |r| RecordingVisit.create!(user: @alice, recording: r, visited_at: instant) }

    RecordingVisit.prune!(keep: 2)

    assert_equal 2, RecordingVisit.where(user: @alice).count
  end
end
