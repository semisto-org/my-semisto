# frozen_string_literal: true

require "test_helper"

class SentryIntegrationTest < ActionDispatch::IntegrationTest
  # #1083 — il y avait ici `parallelize(workers: 1)`, qui n'est PAS un réglage de
  # classe : `parallelize` écrit `Minitest.parallel_executor`, une globale
  # (activesupport `test_case.rb` l. 125). Le dernier appelant chargé décidait
  # pour toute la suite.
  #
  # L'isolation dont ces tests ont réellement besoin est déjà là, et elle est
  # meilleure : la parallélisation de Rails se fait par PROCESSUS, chaque worker
  # joue un test à la fois, et le `teardown` ci-dessous ferme Sentry après
  # chacun. Passer la suite à un worker unique faisait l'inverse de ce que le
  # réglage promettait — TOUS les tests dans le MÊME processus que celui qui
  # initialise Sentry.
  CAPTURE_DSN = "https://abc@o0.ingest.sentry.io/0" # garde-donnees: ok, DSN factice des tests

  teardown do
    Sentry.close if Sentry.initialized?
  end

  test "backend stays uninitialized when sentry dsn is absent" do
    with_env("SENTRY_DSN", nil) do
      Sentry.close if Sentry.initialized?

      refute Sentry.initialized?
    end
  end

  test "capture emits an event through dummy transport and rails integration is loaded" do
    assert defined?(Sentry::Rails)

    Sentry.init do |config|
      config.dsn = CAPTURE_DSN
      config.transport.transport_class = Sentry::DummyTransport
      config.background_worker_threads = 0
      config.enabled_environments = [ Rails.env.to_s ]
      config.traces_sample_rate = 0.0
    end

    Sentry.capture_exception(StandardError.new("boom"))

    events = Sentry.get_current_client.transport.events
    assert_operator events.size, :>=, 1
  end

  test "layout renders sentry meta tags only when sentry dsn is present" do
    with_env("SENTRY_DSN", nil) do
      with_env("SENTRY_RELEASE", nil) do
        html = render_application_layout

        refute_includes html, 'name="sentry-dsn"'
        refute_includes html, 'name="sentry-release"'
      end
    end

    with_env("SENTRY_DSN", "present-test-dsn") do
      with_env("SENTRY_RELEASE", "release-test") do
        html = render_application_layout

        assert_includes html, 'name="sentry-dsn"'
        assert_includes html, 'content="present-test-dsn"'
        assert_includes html, 'name="sentry-environment"'
        assert_includes html, 'content="test"'
        assert_includes html, 'name="sentry-release"'
        assert_includes html, 'content="release-test"'
      end
    end
  end

  # Bug menu mobile (Michael 2026-07-11) : un import STATIQUE de @sentry/browser
  # (CDN jsdelivr) en tête de sentry.js cassait TOUT le bootstrap Stimulus dès que
  # le CDN était injoignable (anti-tracking iOS, bloqueur). Ce test verrouille le
  # nouvel invariant : Sentry est chargé en DYNAMIQUE, gardé par le DSN, et n'est
  # jamais une dépendance dure du démarrage (ni import statique, ni modulepreload).
  test "frontend sentry module never blocks bootstrap: dynamic, DSN-guarded, not preloaded" do
    sentry_js = Rails.root.join("app/javascript/sentry.js").read
    application_js = Rails.root.join("app/javascript/application.js").read
    importmap = Rails.root.join("config/importmap.rb").read

    # application.js charge toujours le module LOCAL `sentry` en premier (hook léger).
    assert_equal 'import "sentry"', application_js.lines.find { |line| line.start_with?("import ") }.strip

    # AUCUN import statique du CDN : c'était la cause racine du bug.
    refute_match(/^import .*@sentry\/browser/, sentry_js, "sentry.js ne doit plus importer statiquement le CDN")
    # Chargement dynamique, gardé par le DSN, avec échec avalé.
    assert_includes sentry_js, 'document.querySelector(\'meta[name="sentry-dsn"]\')?.content'
    assert_match(/if \(dsn\) \{/, sentry_js)
    assert_match(/import\("@sentry\/browser"\)/, sentry_js)
    assert_match(/\.catch\(/, sentry_js)

    # Pin `preload: false` → aucun modulepreload jsdelivr dans le <head>.
    assert_includes importmap,
      'pin "@sentry/browser", to: "https://cdn.jsdelivr.net/npm/@sentry/browser@8/+esm", preload: false'
  end

  private

  def render_application_layout
    ApplicationController.render(inline: "", layout: "application")
  end

  def with_env(name, value)
    previous = ENV[name]
    value.nil? ? ENV.delete(name) : ENV[name] = value

    yield
  ensure
    previous.nil? ? ENV.delete(name) : ENV[name] = previous
  end
end
