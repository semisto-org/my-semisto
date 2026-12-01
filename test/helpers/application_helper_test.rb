require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  # #248 — enum_label rend les valeurs d'enum en FR (jamais la valeur brute).
  test "enum_label returns FR labels for known families" do
    assert_equal "Quotidien", enum_label(:checkins_frequency, "daily")
    assert_equal "Hebdo", enum_label(:checkins_frequency, "weekly")
    assert_equal "Mensuel", enum_label(:checkins_frequency, "monthly")
    # ISC-900 (2026-09-02) : « Cercle » devient « Standard ». La CLÉ ne bouge pas
    # — c'est du vocabulaire de code —, et ce banc le prouve des deux côtés : on
    # interroge toujours `circle`, on lit désormais « Standard ».
    assert_equal "Standard", enum_label(:project_kind, "circle")
    assert_equal "Formation", enum_label(:project_kind, "academy")
    assert_equal "Design", enum_label(:project_kind, "design")
  end

  test "enum_label falls back to a humanized value for unknown keys and blanks" do
    assert_equal "", enum_label(:project_kind, nil)
    assert_equal "", enum_label(:project_kind, "")
    assert_equal "Some value", enum_label(:project_kind, "some_value")
  end

  # ---- ISC-364 : surlignage insensible aux accents (#430) -------------------

  test "highlight_unaccented marks the match in BOTH directions, keeping the accents" do
    # Terme sans accent → texte accentué.
    assert_equal "Voyage en <mark class=\"rounded bg-humus-100 px-0.5 text-loam-800\">Grèce</mark>",
      highlight_unaccented("Voyage en Grèce", "grece")
    # Terme accentué → texte sans accent : le repli vaut des DEUX côtés.
    assert_equal "Voyage en <mark class=\"rounded bg-humus-100 px-0.5 text-loam-800\">Grece</mark>",
      highlight_unaccented("Voyage en Grece", "grèce")
    # La casse est ignorée aussi, et le texte d'origine n'est jamais aplati.
    assert_includes highlight_unaccented("ÉLAGUER les noisetiers", "elaguer"), ">ÉLAGUER</mark>"
  end

  test "highlight_unaccented marks every occurrence and leaves the rest intact" do
    out = highlight_unaccented("Été, arrêté, été", "ete")
    assert_equal 3, out.scan("<mark").size
    assert_includes out, ", arr"
  end

  test "highlight_unaccented returns the plain text when there is nothing to look for" do
    assert_equal "Titre", highlight_unaccented("Titre", nil)
    assert_equal "Titre", highlight_unaccented("Titre", "  ")
    assert_equal "Titre", highlight_unaccented("Titre", "absent")
  end

  test "highlight_unaccented escapes the title — it is user data, never HTML" do
    out = highlight_unaccented("<script>alert(1)</script> Grèce", "grece")
    assert_includes out, "&lt;script&gt;"
    assert_not_includes out, "<script>"
    assert_includes out, ">Grèce</mark>"
  end
end
