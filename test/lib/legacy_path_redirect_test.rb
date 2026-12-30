require "test_helper"

# Michael, 2026-10-27 — les URLs passent en anglais ; les anciens liens en
# français (emails déjà partis, favoris) redirigent. Voir
# app/middleware/legacy_path_redirect.rb.
class LegacyPathRedirectTest < ActiveSupport::TestCase
  VERBS = %w[GET POST PATCH PUT DELETE].freeze

  def build_app
    LegacyPathRedirect.new(->(env) { [ 200, {}, [ "ok" ] ] })
  end

  def call(url, method: "GET")
    build_app.call(Rack::MockRequest.env_for(url, method: method))
  end

  def sample(spec) = spec.gsub(":sorte", spec.include?("subsidies") ? "expenses" : "expense").gsub(%r{:\w+}, "1")

  # Le portail My Semisto est monté sous /my ET à la racine de son hôte : un
  # chemin de la racine se vérifie par son jumeau sous /my.
  # Une redirection du routeur (`get …, to: redirect(…)`) est une cible vivante
  # aussi, mais `recognize_path` ne connaît que les routes à contrôleur.
  def routed?(path)
    [ path, "/my#{path}" ].any? do |candidate|
      redirige?(candidate) || VERBS.any? do |verb|
        Rails.application.routes.recognize_path(candidate, method: verb)
        true
      rescue ActionController::RoutingError
        false
      end
    end
  end

  def redirige?(path)
    Rails.application.routes.routes.any? { |route| route.app.app.is_a?(ActionDispatch::Routing::Redirect) && route.path.match(path) }
  end

  test "every target of the table is a live route" do
    dead = LegacyPathRedirect::PATHS.map(&:last).reject { |spec| routed?(sample(spec)) }
    assert_empty dead, "ces cibles ne mènent nulle part"
  end

  # Un ancien chemin peut retomber sur une route à paramètre (`/notifications/:id`
  # attrape `/notifications/panneau`) : c'est justement ce que le middleware,
  # placé avant le routeur, empêche. Ce qui ne doit plus exister, c'est une
  # route qui DÉCLARE l'ancien chemin.
  test "no route still declares an old path" do
    declared = Rails.application.routes.routes.map { |route| route.path.spec.to_s.delete_suffix("(.:format)") }.to_set
    alive = LegacyPathRedirect::PATHS.map(&:first).select { |spec| declared.include?(spec) }
    assert_empty alive, "ces anciens chemins sont encore déclarés : la table masquerait une route vivante"
  end

  test "a link already sent by email lands on the English path, with a 301" do
    status, headers, = call("https://app.semisto.org/sondage/abc123")
    assert_equal 301, status
    assert_equal "/poll/abc123", headers["location"]

    status, headers, = call("https://app.semisto.org/avis/tok?note=5")
    assert_equal 301, status
    assert_equal "/feedback/tok?note=5", headers["location"]
  end

  test "a form posted to an old path keeps its method, with a 308" do
    status, headers, = call("https://app.semisto.org/avis/tok", method: "POST")
    assert_equal 308, status
    assert_equal "/feedback/tok", headers["location"]
  end

  test "the most specific old path wins over a parameter" do
    assert_equal "/my/notebooks/propose", LegacyPathRedirect.target_for("/my/carnets/proposer")
    assert_equal "/my/notebooks/42", LegacyPathRedirect.target_for("/my/carnets/42")
    assert_equal "/my/semos/guide/demurrage", LegacyPathRedirect.target_for("/my/semos/guide/fonte")
  end

  test "the format extension follows" do
    assert_equal "/api/v1/administratio/fiscal-years/3.json",
                 LegacyPathRedirect.target_for("/api/v1/administratio/exercices/3.json")
  end

  test "live paths and the published plans host pass through" do
    assert_equal 200, call("https://app.semisto.org/poll/abc123").first
    assert_equal 200, call("https://app.semisto.org/projects/3").first
    assert_equal 200, call("https://design.semisto.org/avis/tok").first
  end
end
