# Michael 2026-07-14 — voir app/middleware/canonical_host_redirect.rb.
# require_relative direct : à ce stade l'autoloader Zeitwerk n'est pas
# encore configuré pour app/middleware (constant sinon introuvable ici).
require_relative "../../app/middleware/canonical_host_redirect"

Rails.application.config.middleware.insert_before(
  ActionDispatch::SSL, CanonicalHostRedirect
) if Rails.env.production?
