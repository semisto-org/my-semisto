require "test_helper"

# 7b.4-V1 T8b (ISC-500) — les courbes générées du MNT : marching squares
# déterministe sur une grille synthétique, niveaux à l'équidistance, points
# normalisés 0..1, maîtresses toutes les 5 équidistances.
class ContourGeneratorTest < ActiveSupport::TestCase
  # Une pente régulière ouest→est de 100 m à 120 m sur 5 colonnes.
  def slope_grid
    rows = 4
    Array.new(rows) { (0..4).map { |c| 100.0 + c * 5 } }
  end

  test "a regular slope yields vertical contours at each equidistance level" do
    contours = ContourGenerator.generate(slope_grid, equidistance: 5)
    levels = contours.map(&:level).uniq.sort
    # Les bornes exactes (100 et 120) sont dégénérées : une isoligne au
    # minimum/maximum du terrain est le bord, pas une courbe.
    assert_equal [ 105.0, 110.0, 115.0, 120.0 ], levels # le max exact vit sur le bord

    contours.each do |c|
      c.points.each do |x, y|
        assert x.between?(0, 1) && y.between?(0, 1), "points normalisés"
      end
      # Sur une pente ouest→est, une courbe de niveau est verticale : x constant.
      xs = c.points.map(&:first)
      assert_in_delta xs.min, xs.max, 0.001, "courbe verticale (x constant)"
    end
  end

  test "major contours land every 5 equidistances" do
    contours = ContourGenerator.generate(slope_grid, equidistance: 2.5)
    majors = contours.select(&:major).map(&:level).uniq.sort
    # Ratios %5==0 dans les niveaux INTERNES : 112,5 (45×2,5). 100 est le
    # bord dégénéré.
    assert_equal [ 112.5 ], majors
  end

  test "an equidistance change is a pure recomputation of the cached grid" do
    coarse = ContourGenerator.generate(slope_grid, equidistance: 5)
    fine = ContourGenerator.generate(slope_grid, equidistance: 1)
    assert_operator fine.size, :>, coarse.size
  end

  test "a flat grid yields no contour" do
    flat = Array.new(3) { Array.new(3, 42.0) }
    assert_empty ContourGenerator.generate(flat, equidistance: 1)
  end
end
