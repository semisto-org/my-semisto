require "test_helper"

# One decision, one line (Michael, 2026-12-24): recorded in the meeting and
# written again in the minutes, it is still a single decision.
class MeetingDecisionReaderTest < ActiveSupport::TestCase
  setup do
    @one = users(:one)
    @hub = hubs(:wallonie)
    project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @one, access: "all_access")
    schedule = project.install_tool!(kind: "schedule", name: "Agenda", creator: @one).root_recording
    @entry = Recording.compose!(bucket: project, creator: @one, parent: schedule,
                                recordable: ScheduleEntry.new(starts_at: 1.day.ago), title: "Conseil").recordable
  end

  def record(subject, outcome = nil, **more) = @entry.register_decisions.create!(subject: subject, outcome: outcome, created_by: @one, **more)
  def write(html) = @entry.update!(minutes: html)
  def texts = MeetingDecisionReader.lines(ScheduleEntry.find(@entry.id)).map(&:text)

  test "the minutes repeating a recorded decision in other words add nothing" do
    record("Budget 2027", "Le budget 2027 est approuvé avec une réserve de 5 000 euros")
    write("<h2>Décisions</h2><ul>" \
          "<li>Approbation du budget 2027, avec une réserve de 5 000 euros ;</li>" \
          "<li>la serre du site pilote est vendue au profit de deux tunnels ;</li></ul>")
    assert_equal [ "Budget 2027 : Le budget 2027 est approuvé avec une réserve de 5 000 euros",
                   "La serre du site pilote est vendue au profit de deux tunnels" ], texts
  end

  test "what is no decision never enters" do
    write("<h2>Nos décisions prises</h2><p>Quatre décisions ont été enregistrées :</p><ul>" \
          "<li>Restent ouverts : le nom du projet et la date</li><li>#{'mot ' * 200}</li>" \
          "<li>Aucune décision sur le logo</li><li>Le marché de Noël est annulé</li></ul>" \
          "<h2>Suites</h2><ul><li>Prévenir la commune</li></ul>")
    assert_equal [ "Le marché de Noël est annulé" ], texts
  end

  test "a heading about a decision is a discussion, not the section" do
    write("<h2>Sur la décision d'annuler le cursus</h2><p>Longue discussion sur le cursus.</p>")
    assert_empty texts
    write("<h3>2. Décision</h3><p>Le cursus est annulé.</p>")
    assert_equal [ "Le cursus est annulé." ], texts
  end

  test "a reworded decision or a dismissed line does not come back" do
    write("<h2>Décisions</h2><ul><li>Le marché de Noël est annulé</li><li>Tour de table des envies</li></ul>")
    record("Pas de vente en décembre", minutes_line: "Le marché de Noël est annulé")
    record("Tour de table des envies", dismissed_at: Time.current)
    assert_equal [ "Pas de vente en décembre" ], texts
    assert_equal 1, @entry.reload.meeting_decisions.size, "the meeting page does not show the dismissed one"
  end

  test "two short decisions sharing a word stay two" do
    write("<h2>Décisions</h2><ul><li>Budget Academy approuvé</li><li>Budget Pépinière approuvé</li></ul>")
    assert_equal 2, texts.size
  end

  test "split makes a subject and its outcome" do
    assert_equal [ "Lieu", "à Yvoir" ], MeetingDecisionReader.split("Lieu : à Yvoir")
    assert_equal [ "Le lieu est Yvoir", nil ], MeetingDecisionReader.split("Le lieu est Yvoir")
    subject, outcome = MeetingDecisionReader.split("La réunion a lieu à Yvoir. #{'Et ' * 100}")
    assert_equal "La réunion a lieu à Yvoir.", subject
    assert outcome.start_with?("Et Et")
    subject, outcome = MeetingDecisionReader.split("mot " * 90)
    assert_operator subject.length, :<=, MeetingDecision::SUBJECT_MAX
    assert outcome.present?
  end

  test "a replacement is another decision of the hub, never a circle" do
    a, b = record("A"), record("B")
    assert_not a.update(superseded_by: a)
    assert a.reload.update(superseded_by: b)
    assert_not b.update(superseded_by: a)
    assert_not b.reload.update(owner_id: 0)
  end
end
