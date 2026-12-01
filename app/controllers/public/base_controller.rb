module Public
  # Base for the UNAUTHENTICATED public viewer. It deliberately does NOT inherit
  # from ApplicationController — no Authentication, no Tenancy, no Current.hub.
  # This is the security boundary: nothing here can read a session, switch a hub,
  # or reach an authenticated write path. Read-only by construction.
  class BaseController < ActionController::Base
    layout "public"

    # No CSRF protection needed: this controller exposes GET-only, read-only
    # actions and never mutates state. (We still never define non-GET actions here.)
    allow_browser versions: :modern

    around_action :use_public_locale

    private

    # Public pages have no signed-in user; fall back to the app default locale.
    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
