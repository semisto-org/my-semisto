require "test_helper"

# 2026-11-04 — une mission d'un seul jour se dit « le 12 septembre 2026 ».
# La clé YAML `on:` se lisait `true` : la traduction manquait sur la carte.
class MissionsHelperTest < ActionView::TestCase
  test "une mission d'un seul jour" do
    mission = Mission.new(duration_kind: "one_off", starts_on: Date.new(2026, 9, 12), ends_on: Date.new(2026, 9, 12))
    assert_equal "Ponctuelle, le 12 septembre 2026", mission_duration_label(mission)
  end
end
