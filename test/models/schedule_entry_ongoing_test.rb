require "test_helper"

# 2026-11-27 (Michael) — « faire ressortir visuellement l'événement en cours ».
# `ScheduleEntry#ongoing?` est la seule définition lue par le panneau Agenda de
# la My Bar et par le calendrier.
class ScheduleEntryOngoingTest < ActiveSupport::TestCase
  NOW = Time.zone.parse("2026-03-11 12:00")

  def bar_entry(**attrs) = ScheduleEntry.new({ starts_at: NOW - 10.minutes, ends_at: NOW + 50.minutes }.merge(attrs))

  test "commencé et pas fini : en cours" do
    assert bar_entry.ongoing?(NOW)
  end

  test "pas encore commencé : pas en cours" do
    assert_not bar_entry(starts_at: NOW + 5.minutes).ongoing?(NOW)
  end

  test "fini : pas en cours" do
    assert_not bar_entry(starts_at: NOW - 2.hours, ends_at: NOW).ongoing?(NOW)
  end

  test "sans fin déclarée, il dure une heure" do
    assert bar_entry(starts_at: NOW - 59.minutes, ends_at: nil).ongoing?(NOW)
    assert_not bar_entry(starts_at: NOW - 61.minutes, ends_at: nil).ongoing?(NOW)
  end

  test "toute la journée, réunion clôturée : jamais en cours" do
    assert_not bar_entry(all_day: true).ongoing?(NOW)
    assert_not bar_entry(meeting_ended_at: NOW - 1.minute).ongoing?(NOW)
  end
end
