require "test_helper"

# ISC-1347 (#1274) — LA TUILE DE FAMILLE, MESURÉE.
#
# Un glyphe posé sur une pastille de couleur est un COMPOSANT D'INTERFACE : WCAG
# 2.1 §1.4.11 « Non-text Contrast » lui demande 3:1, et c'est le seuil que
# `SidebarSurfacesContrastTest` applique déjà au trait du marqueur de ping non
# lu. On mesure donc chaque famille, avec la même arithmétique et les mêmes
# tokens LUS dans `application.css` — un cran éclairci fait rougir ce banc au
# lieu de laisser une valeur périmée dans un commentaire.
#
# On mesure AUSSI la tuile contre le panneau : une teinte qu'on ne distingue pas
# du blanc ne dit aucune famille, si joli que soit le glyphe qu'elle porte.
class NotificationFamilyContrastTest < ActiveSupport::TestCase
  include WcagContrastHelper

  BLANC = "#ffffff".freeze # la surface du panneau depuis ISC-902

  # Le seuil des composants d'interface (WCAG 2.1 §1.4.11), repris tel quel de
  # `SidebarSurfacesContrastTest::SEUIL_APPEL_TRAIT` : il n'y a pas deux
  # définitions du « ça se voit » dans la même app.
  SEUIL_GLYPHE = 3.0
  # La tuile contre le panneau se juge au seuil de PERCEPTIBILITÉ des surfaces
  # (`BackgroundTintContrastTest::SEUIL_SURFACE`), pas à celui du texte : elle
  # porte une famille, elle ne se lit pas.
  SEUIL_TUILE = 1.03

  test "le glyphe de chaque famille tient sur sa tuile" do
    statement = NotificationsHelper::FAMILLES.map do |family, tints|
      tile = token(tints[:tuile])
      ink = token(tints[:encre])
      [ family, tile, ink, contraste(tile, ink), contraste(tile, BLANC) ]
    end

    # Le relevé, IMPRIMÉ : c'est ce qui va dans la PR, et il vient du calcul.
    puts "\n  famille      tuile     encre     glyphe/tuile  tuile/panneau"
    statement.each { |f, t, e, g, p| puts format("  %-12s %-9s %-9s %10.2f:1 %12.2f:1", f, t, e, g, p) }

    statement.each do |family, tile, ink, glyph, panel|
      assert_operator glyph, :>=, SEUIL_GLYPHE,
        "famille « #{family} » : glyphe #{ink} sur tuile #{tile} = #{glyph}:1, " \
        "sous le seuil des composants d'interface #{SEUIL_GLYPHE}"
      assert_operator panel, :>=, SEUIL_TUILE,
        "famille « #{family} » : tuile #{tile} sur le panneau blanc = #{panel}:1, " \
        "sous le seuil de perceptibilité #{SEUIL_TUILE} — une tuile qu'on ne voit pas " \
        "ne dit aucune famille"
    end
  end

  # Deux familles qui partageraient exactement la même tuile se confondraient à
  # l'œil : c'est le critère de Michael (« distinguer sans lire le verbe »)
  # ramené à une mesure. Le `data-famille` de la tuile reste l'oracle du banc
  # système ; ici on garde la COULEUR.
  test "deux familles ne portent jamais la même teinte" do
    tints = NotificationsHelper::FAMILLES.transform_values { |t| t[:tuile] }
    duplicates = tints.values.tally.select { |_, n| n > 1 }.keys

    assert_empty duplicates,
      "ces teintes servent deux familles : #{duplicates.join(', ')} — " \
      "elles se confondraient côte à côte dans la sidebar"
  end
end
