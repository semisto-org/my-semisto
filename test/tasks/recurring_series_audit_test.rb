require "test_helper"
require "rake"

# 2026-11-02 — `schedule:recurring_audit` : signale les doublons d'occurrences et
# repose l'avenir des séries que « modifier toute la série » avait vidé.
class RecurringSeriesAuditTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 26, 12, 30)
    @user = users(:one)
    @project = Project.create!(hub: hubs(:wallonie), name: "Midis", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @recurring_series = Recording.compose!(bucket: @project, creator: @user, parent: schedule, title: "Les midis",
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 2, 12),
                                                                  recurrence: "weekly", recurrence_role: "series"))
    @series = @recurring_series.recordable
    RecurrenceExpander.expand!(@series, until_date: Date.new(2026, 11, 30))
    Rails.application.load_tasks unless Rake::Task.task_defined?("schedule:recurring_audit")
  end

  teardown { travel_back }

  def run_task(confirm: nil)
    task = Rake::Task["schedule:recurring_audit"]
    task.reenable
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
  end

  def actives = @series.series_instances.reload.select { |i| i.recording.status == "active" }

  test "avenir vidé : signalé en lecture seule, reposé avec CONFIRM, l'occurrence supprimée seule reste supprimée" do
    single = @series.series_instances.find_by!(starts_at: Time.zone.local(2026, 11, 2, 12)).recording
    single.trash!
    travel 1.minute
    # L'ancien geste de « modifier toute la série » : tout l'avenir jeté d'un coup, resté attaché.
    @series.series_instances.where("starts_at > ?", Time.zone.local(2026, 11, 3)).each { |i| i.recording.trash! }
    assert_empty actives

    output = run_task
    assert_match(/AVENIR VIDÉ : 4 occurrences/, output)
    assert_empty actives, "la lecture seule n'écrit rien"

    run_task(confirm: "oui-reparer")
    assert_equal [ 9, 16, 23, 30 ], actives.map(&:starts_at).sort.first(4).map(&:day)
    assert_not actives.any? { |i| i.starts_at.day == 2 }, "supprimée seule : on n'y touche pas"
  end

  test "doublon : deux occurrences actives à la même date sont signalées, pas fusionnées" do
    first = @series.series_instances.find_by!(starts_at: Time.zone.local(2026, 11, 9, 12))
    Recording.compose!(bucket: @project, creator: @user, parent: @recurring_series.parent, title: "Les midis",
                       recordable: ScheduleEntry.new(starts_at: first.starts_at, recurrence_role: "instance",
                                                     series_id: @series.id))

    output = run_task(confirm: "oui-reparer")
    assert_match(/DOUBLON le 2026-11-09/, output)
    assert_equal 2, actives.count { |i| i.starts_at.day == 9 }
  end
end
