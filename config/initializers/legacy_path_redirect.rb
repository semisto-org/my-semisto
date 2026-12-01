# Michael, 2026-10-27 — les anciens chemins en français redirigent vers les
# nouveaux, en anglais : voir app/middleware/legacy_path_redirect.rb.
# require_relative direct, pour la même raison que canonical_host_redirect.rb.
require_relative "../../app/middleware/legacy_path_redirect"

Rails.application.config.middleware.insert_before(Rack::Runtime, LegacyPathRedirect)
