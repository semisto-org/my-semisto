require "test_helper"

# 2026-11-28 — « Coordination Academy » deux fois les 2 et 9 décembre. Une
# occurrence détachée (« cet événement », annulation) ou purgée de la corbeille
# laissait sa date libre, et la passe de nuit de `ScheduleExpansionJob` y
# reposait une occurrence neuve, passé compris. La règle retient désormais ces
# dates (`recurrence_exceptions`) et la passe de nuit ne touche plus au passé.
class CalendarRecurrenceNoResurrectionTest < ActionDispatch::IntegrationTest
  TITRE = "Coordination Academy"

  setup do
    travel_to Time.zone.local(2026, 10, 26, 12, 30)
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    post calendar_events_path, params: {
      target_project_id: "hub",
      schedule_entry: { title: TITRE, starts_at: "2026-11-04T09:00", ends_at: "2026-11-04T11:30",
                        recurrence: "weekly", meeting_mode: "0", participant_ids: [ @user.id ] }
    }
    perform_enqueued_jobs
    @serie = ScheduleEntry.find_by!(recurrence_role: "series")
  end

  teardown { travel_back }

  def occurrence_du(jour)
    @serie.series_instances.reload.find { |i| i.starts_at.to_date == jour }
  end

  def actives_du(jour)
    ScheduleEntry.joins(:recording).merge(Recording.active)
                 .where(recurrence_role: %w[instance standalone])
                 .where(starts_at: jour.all_day).count
  end

  test "une occurrence détachée (« cet événement ») n'est pas reposée la nuit suivante" do
    jour = Date.new(2026, 12, 2)
    occurrence_du(jour).detach_from_series!

    ScheduleExpansionJob.perform_now
    assert_equal 1, actives_du(jour), "une seule réunion le 2 décembre"
    assert_includes @serie.reload.recurrence_exceptions, jour
  end

  test "une occurrence purgée de la corbeille n'est pas reposée" do
    jour = Date.new(2026, 12, 9)
    occurrence_du(jour).recording.trash!

    travel_to Time.zone.local(2026, 11, 26, 4, 0)
    TrashPurgeJob.perform_now
    assert_nil occurrence_du(jour), "partie pour de bon"

    travel_to Time.zone.local(2026, 11, 26, 5, 40)
    ScheduleExpansionJob.perform_now
    assert_nil occurrence_du(jour), "la date reste vide"
    assert_equal 0, actives_du(jour)
  end

  test "la passe de nuit ne repose jamais une date passée" do
    jour = Date.new(2026, 11, 4)
    occurrence_du(jour).update_columns(series_id: nil, recurrence_role: "standalone") # détachée avant le correctif

    travel_to Time.zone.local(2026, 11, 26, 5, 40)
    ScheduleExpansionJob.perform_now
    assert_equal 1, actives_du(jour), "la réunion du 4 novembre reste seule"
  end

  test "modifier toute la série redéroule l'avenir, sans retenir les dates jetées" do
    serie_rec = @serie.recording
    patch schedule_entry_path(serie_rec), params: {
      scope: "all", schedule_entry: { title: TITRE, starts_at: "2026-11-04T10:00", ends_at: "2026-11-04T12:00" }
    }
    assert_empty @serie.reload.recurrence_exceptions
    assert_equal 1, actives_du(Date.new(2026, 12, 2))
  end
end
