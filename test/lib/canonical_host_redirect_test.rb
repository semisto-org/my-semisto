require "test_helper"

class CanonicalHostRedirectTest < ActiveSupport::TestCase
  def build_app
    inner = ->(env) { [ 200, {}, [ "ok" ] ] }
    CanonicalHostRedirect.new(inner)
  end

  test "redirects a legacy host to the canonical host, preserving path and query" do
    with_env("CANONICAL_HOST" => "app.semisto.org", "MY_SEMISTO_HOST" => nil) do
      status, headers, _ = build_app.call(Rack::MockRequest.env_for(
        "https://terranova.semisto.org/hub_settings/people?foo=bar"
      ))

      assert_equal 301, status
      assert_equal "https://app.semisto.org/hub_settings/people?foo=bar", headers["Location"]
    end
  end

  test "does not redirect the canonical host" do
    with_env("CANONICAL_HOST" => "app.semisto.org", "MY_SEMISTO_HOST" => nil) do
      status, = build_app.call(Rack::MockRequest.env_for("https://app.semisto.org/"))
      assert_equal 200, status
    end
  end

  test "does not redirect the dedicated My Semisto host" do
    with_env("CANONICAL_HOST" => "app.semisto.org", "MY_SEMISTO_HOST" => "my.semisto.org") do
      status, = build_app.call(Rack::MockRequest.env_for("https://my.semisto.org/"))
      assert_equal 200, status
    end
  end

  test "does not redirect the health check endpoint" do
    with_env("CANONICAL_HOST" => "app.semisto.org", "MY_SEMISTO_HOST" => nil) do
      status, = build_app.call(Rack::MockRequest.env_for("https://terranova.semisto.org/up"))
      assert_equal 200, status
    end
  end

  # ── Refonte, étape 8 — l'adresse unique my.semisto.org ────────────────────

  test "once my.semisto.org is canonical, it serves the whole app and app.semisto.org sends pages there" do
    with_env("CANONICAL_HOST" => "my.semisto.org", "MY_SEMISTO_HOST" => "my.semisto.org") do
      status, = build_app.call(Rack::MockRequest.env_for("https://my.semisto.org/projects"))
      assert_equal 200, status

      status, headers, _ = build_app.call(Rack::MockRequest.env_for("https://app.semisto.org/projects/12?onglet=1"))
      assert_equal 301, status
      assert_equal "https://my.semisto.org/projects/12?onglet=1", headers["Location"]
    end
  end

  test "machines plugged on an old address are served in place: API, MCP, OAuth, webhooks" do
    with_env("CANONICAL_HOST" => "my.semisto.org", "MY_SEMISTO_HOST" => "my.semisto.org") do
      %w[/api/v1/plant/species /mcp /oauth/token /.well-known/oauth-authorization-server /rails/action_mailbox/postmark/inbound_emails].each do |chemin|
        status, = build_app.call(Rack::MockRequest.env_for("https://app.semisto.org#{chemin}"))
        assert_equal 200, status, chemin
      end
      status, = build_app.call(Rack::MockRequest.env_for("https://app.semisto.org/stripe/webhook", method: "POST"))
      assert_equal 200, status, "a POST is never redirected: it would be lost"
    end
  end

  private

  def with_env(vars)
    previous = vars.keys.index_with { |k| ENV[k] }
    vars.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end
end
