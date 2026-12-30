require "test_helper"

# Michael, 2026-12-30: code and addresses are always in English; only what is
# shown on screen is in French. The React screens are guarded by
# frontend/src/app/legacyPaths.test.ts, the API and the internal doors here.
class EnglishRoutePathsTest < ActiveSupport::TestCase
  LEGACY = JSON.parse(Rails.root.join("config/legacy_api_paths.json").read).freeze

  # Every word that has left the API addresses, minus those that live on in
  # English (or as the proper name of a tool).
  FRENCH = begin
    segments = ->(paths) { paths.flat_map { |path| path.split("/") }.reject { |s| s.empty? || s.start_with?(":") }.to_set }
    segments.(LEGACY.map(&:first)) - segments.(LEGACY.map(&:last))
  end

  def declared_paths
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      path if path.start_with?("/api/v1/", "/open/")
    end.uniq
  end

  test "no API address uses a French word that was removed" do
    offenders = declared_paths.select { |path| path.split("/").any? { |segment| FRENCH.include?(segment) } }
    assert_empty offenders, "Addresses are written in English (CLAUDE.md)"
  end

  test "every former API address leads to a living one" do
    declared = declared_paths.map { |path| path.gsub(/:\w+/, ":x") }.to_set
    lost = LEGACY.map(&:last).reject do |path|
      target = "/api/v1/#{path.delete_prefix("/").delete_prefix("api/v1/")}".gsub(/:\w+/, ":x")
      declared.include?(target) || declared.any? { |d| d.start_with?("#{target}/") } || recognised?(target.gsub(":x", "1"))
    end
    assert_empty lost
  end

  private

  def recognised?(path)
    %i[get post patch put delete].any? do |verb|
      Rails.application.routes.recognize_path(path, method: verb)[:controller].to_s.start_with?("api/")
    rescue ActionController::RoutingError
      false
    end
  end
end
