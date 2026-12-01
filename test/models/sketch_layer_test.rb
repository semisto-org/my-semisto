require "test_helper"

# ISC-602 — la règle de forme des traits vit au modèle : le canvas ET l'API
# polymorphe passent par la même porte. Un trait est {tool, color, size,
# points[[x,y,pression]]}, tout en 0..1 pour les coordonnées et la pression.
class SketchLayerTest < ActiveSupport::TestCase
  def stroke(overrides = {})
    { "tool" => "pen", "color" => "#1a1a1a", "size" => 5,
      "points" => [ [ 0.1, 0.2, 0.5 ], [ 0.3, 0.4, 0.8 ] ] }.merge(overrides)
  end

  test "a sound layer with pen and marker strokes is valid" do
    layer = SketchLayer.new(name: "Croquis terrain",
                            strokes: [ stroke, stroke("tool" => "marker", "color" => "#ffd43b", "size" => 10) ])
    assert layer.valid?, layer.errors.full_messages.join(", ")
  end

  test "the name is required and bounded" do
    assert_not SketchLayer.new(name: "").valid?
    assert_not SketchLayer.new(name: "x" * 81).valid?
  end

  test "strokes must be an array of well-formed strokes" do
    refusés = [
      "pas un tableau",
      [ "pas un hash" ],
      [ stroke("tool" => "spray") ],
      [ stroke("color" => "rouge") ],
      [ stroke("color" => "#12345") ],
      [ stroke("size" => 0) ],
      [ stroke("size" => 999) ],
      [ stroke("points" => []) ],
      [ stroke("points" => [ [ 0.5, 0.5 ] ]) ],              # pression manquante
      [ stroke("points" => [ [ 1.2, 0.5, 0.5 ] ]) ],         # hors scène
      [ stroke("points" => [ [ 0.5, 0.5, 1.5 ] ]) ],         # pression hors borne
      [ stroke("points" => [ [ "a", 0.5, 0.5 ] ]) ]
    ]
    refusés.each do |strokes|
      assert_not SketchLayer.new(name: "Croquis", strokes: strokes).valid?,
                 "aurait dû refuser : #{strokes.inspect[0, 80]}"
    end
  end

  test "the sanity caps refuse runaway payloads" do
    trop_de_traits = Array.new(SketchLayer::MAX_STROKES + 1) { stroke }
    assert_not SketchLayer.new(name: "Croquis", strokes: trop_de_traits).valid?

    trop_de_points = [ stroke("points" => Array.new(SketchLayer::MAX_POINTS + 1) { [ 0.5, 0.5, 0.5 ] }) ]
    assert_not SketchLayer.new(name: "Croquis", strokes: trop_de_points).valid?
  end
end
