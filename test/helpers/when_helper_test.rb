require "test_helper"

# Redesign 2026-10-24 (PR 3) — une seule façon de dire « quand ».
class WhenHelperTest < ActionView::TestCase
  include WhenHelper

  NOW = Time.zone.parse("2026-10-23 09:18")

  def texte(moment) = when_text(moment, NOW)

  test "chaque palier, du plus proche au plus lointain" do
    assert_equal "à l'instant", texte(NOW - 20.seconds)
    assert_equal "il y a 12 min", texte(NOW - 12.minutes)
    assert_equal "il y a 2 h", texte(Time.zone.parse("2026-10-23 07:05"))
    assert_equal "hier à 16 h 42", texte(Time.zone.parse("2026-10-22 16:42"))
    assert_equal "hier à 16 h", texte(Time.zone.parse("2026-10-22 16:00"))
    assert_equal "mardi", texte(Time.zone.parse("2026-10-20 11:00"))
    assert_match(/\A12 oct\.?\z/, texte(Time.zone.parse("2026-10-12 11:00")))
    assert_match(/\A12 oct\.? 2025\z/, texte(Time.zone.parse("2025-10-12 11:00")))
  end

  test "le titre porte la date complète, et la balise est un <time>" do
    html = at_time(Time.zone.parse("2026-10-23 09:10"), now: NOW)
    assert_includes html, "<time"
    assert_includes html, "il y a 8 min"
    assert_includes html, "vendredi 23 octobre 2026 à 9 h 10"
    assert_includes html, "datetime=\"2026-10-23T09:10:00+02:00\""
  end

  test "l'heure se dit à la française, dans le fuseau du hub" do
    assert_equal "9 h 05", when_hour(Time.zone.parse("2026-10-23 09:05"))
    utc = Time.utc(2026, 10, 23, 7, 5) # 9 h 05 à Bruxelles
    assert_includes at_time(utc, now: NOW + 3.hours), "9 h 05"
  end

  test "une durée en heures et minutes" do
    assert_equal "2 h 15", duration(2.25)
    assert_equal "45 min", duration(0.75)
    assert_equal "3 h", duration(3)
    assert_equal "0 min", duration(0)
  end

  test "rien pour un moment absent" do
    assert_equal "", at_time(nil)
  end
end
