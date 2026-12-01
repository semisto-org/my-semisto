require "test_helper"

# 2026-11-27 (Michael) — « faire ressortir visuellement l'événement en cours ».
# `ScheduleEntry#ongoing?` est la seule définition lue par le panneau Agenda de
# la My Bar et par le calendrier.
class ScheduleEntryOngoingTest < ActiveSupport::TestCase
  MAINTENANT = Time.zone.parse("2026-03-11 12:00")

  def entree(**attrs) = ScheduleEntry.new({ starts_at: MAINTENANT - 10.minutes, ends_at: MAINTENANT + 50.minutes }.merge(attrs))

  test "commencé et pas fini : en cours" do
    assert entree.ongoing?(MAINTENANT)
  end

  test "pas encore commencé : pas en cours" do
    assert_not entree(starts_at: MAINTENANT + 5.minutes).ongoing?(MAINTENANT)
  end

  test "fini : pas en cours" do
    assert_not entree(starts_at: MAINTENANT - 2.hours, ends_at: MAINTENANT).ongoing?(MAINTENANT)
  end

  test "sans fin déclarée, il dure une heure" do
    assert entree(starts_at: MAINTENANT - 59.minutes, ends_at: nil).ongoing?(MAINTENANT)
    assert_not entree(starts_at: MAINTENANT - 61.minutes, ends_at: nil).ongoing?(MAINTENANT)
  end

  test "toute la journée, réunion clôturée : jamais en cours" do
    assert_not entree(all_day: true).ongoing?(MAINTENANT)
    assert_not entree(meeting_ended_at: MAINTENANT - 1.minute).ongoing?(MAINTENANT)
  end
end
