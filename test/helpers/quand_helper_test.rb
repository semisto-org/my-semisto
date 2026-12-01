require "test_helper"

# Redesign 2026-10-24 (PR 3) — une seule façon de dire « quand ».
class QuandHelperTest < ActionView::TestCase
  include QuandHelper

  MAINTENANT = Time.zone.parse("2026-10-23 09:18")

  def texte(moment) = quand_texte(moment, MAINTENANT)

  test "chaque palier, du plus proche au plus lointain" do
    assert_equal "à l'instant", texte(MAINTENANT - 20.seconds)
    assert_equal "il y a 12 min", texte(MAINTENANT - 12.minutes)
    assert_equal "il y a 2 h", texte(Time.zone.parse("2026-10-23 07:05"))
    assert_equal "hier à 16 h 42", texte(Time.zone.parse("2026-10-22 16:42"))
    assert_equal "hier à 16 h", texte(Time.zone.parse("2026-10-22 16:00"))
    assert_equal "mardi", texte(Time.zone.parse("2026-10-20 11:00"))
    assert_match(/\A12 oct\.?\z/, texte(Time.zone.parse("2026-10-12 11:00")))
    assert_match(/\A12 oct\.? 2025\z/, texte(Time.zone.parse("2025-10-12 11:00")))
  end

  test "le titre porte la date complète, et la balise est un <time>" do
    html = quand(Time.zone.parse("2026-10-23 09:10"), maintenant: MAINTENANT)
    assert_includes html, "<time"
    assert_includes html, "il y a 8 min"
    assert_includes html, "vendredi 23 octobre 2026 à 9 h 10"
    assert_includes html, "datetime=\"2026-10-23T09:10:00+02:00\""
  end

  test "l'heure se dit à la française, dans le fuseau du hub" do
    assert_equal "9 h 05", quand_heure(Time.zone.parse("2026-10-23 09:05"))
    utc = Time.utc(2026, 10, 23, 7, 5) # 9 h 05 à Bruxelles
    assert_includes quand(utc, maintenant: MAINTENANT + 3.hours), "9 h 05"
  end

  test "une durée en heures et minutes" do
    assert_equal "2 h 15", duree(2.25)
    assert_equal "45 min", duree(0.75)
    assert_equal "3 h", duree(3)
    assert_equal "0 min", duree(0)
  end

  test "rien pour un moment absent" do
    assert_equal "", quand(nil)
  end
end
