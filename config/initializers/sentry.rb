# frozen_string_literal: true

require Rails.root.join("app/lib/sentry_scrubber").to_s

if ENV["SENTRY_DSN"].present?
  Sentry.init do |config|
    config.dsn = ENV["SENTRY_DSN"]
    config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
    config.send_default_pii = false
    config.environment = Rails.env.to_s
    # nil lets Sentry auto-detect the release from git; Hatchbox can inject SENTRY_RELEASE.
    config.release = ENV["SENTRY_RELEASE"].presence
    config.traces_sample_rate = 0.0
    config.before_send = SentryScrubber
    # #1381 — ce qu'on RAPPORTE sans lever (`Rails.error.report`, ex. un élément
    # que la purge de la corbeille n'a pas pu détruire) doit arriver à Sentry.
    # sentry-rails ne s'abonne pas au rapporteur de Rails par défaut : sans
    # cette ligne, un échec rattrapé serait un échec silencieux. Pas de double
    # envoi pour ce qui remonte déjà par Rack ou ActiveJob : Sentry marque
    # chaque exception capturée et ne la renvoie pas.
    config.rails.register_error_subscriber = true
  end
end
