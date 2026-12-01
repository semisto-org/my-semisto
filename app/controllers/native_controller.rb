class NativeController < ApplicationController
  allow_unauthenticated_access only: :path_configuration

  # Hotwire Native path configuration — keeps the web app native-ready
  # (a future iOS/Android shell fetches this to drive native navigation).
  def path_configuration
    render json: {
      settings: { screenshots_enabled: true },
      rules: [
        { patterns: [ "/new$", "/edit$" ], properties: { context: "modal" } },
        { patterns: [ "/session/new$", "/passwords" ], properties: { context: "modal" } },
        { patterns: [ ".*" ], properties: { context: "default", pull_to_refresh_enabled: true } }
      ]
    }
  end
end
