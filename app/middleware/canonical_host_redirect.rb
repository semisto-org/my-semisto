# Michael 2026-07-14 : terranova.semisto.org et app.semisto.org pointent
# tous deux vers cette app en prod (bascule DNS historique jamais nettoyée).
# Ce middleware canonicalise : tout host autre que CANONICAL_HOST (ou le host
# dédié My Semisto, tant qu'il reste un site à part) est redirigé en 301 vers
# CANONICAL_HOST, chemin + query préservés. Rack-level (avant le routing) pour
# couvrir toutes les routes sans dupliquer la règle dans chaque contrôleur.
#
# Refonte, étape 8 (Michael, 2026-10-18) — l'adresse unique my.semisto.org
# (`Adresse`). Ce qui redirige, c'est ce qu'un NAVIGATEUR suit sans rien perdre :
# une page (GET/HEAD). Les machines déjà branchées sur une ancienne adresse —
# l'API et le serveur MCP (le Semisto Designer, les assistants connectés par
# OAuth), les webhooks (Stripe, chatbots), les mails entrants — continuent d'y
# être servies sur place : un POST redirigé en 301 se perd, et un client OAuth
# ne suit pas un changement d'émetteur.
class CanonicalHostRedirect
  EXCLUDED_PATHS = %w[/up].freeze
  SERVED_IN_PLACE = %r{\A/(api|mcp|oauth|\.well-known|rails/action_mailbox)(/|\z)}

  def initialize(app)
    @app = app
  end

  def call(env)
    canonical_host = Address.canonical_form
    request = Rack::Request.new(env)

    if redirect?(request, canonical_host)
      url = URI(request.url)
      url.host = canonical_host
      return [ 301, { "Location" => url.to_s, "Content-Type" => "text/html" }, [] ]
    end

    @app.call(env)
  end

  private

  def redirect?(request, canonical_host)
    return false if request.host == canonical_host
    return false if EXCLUDED_PATHS.include?(request.path)
    return false unless request.get? || request.head?
    return false if request.path.match?(SERVED_IN_PLACE)
    return false if Address.dedicated_portal?(request.host)

    # #1326 — `design.semisto.org` est la VITRINE des plans publiés : un second
    # site, comme My Semisto. Sans cette exclusion, chaque visiteur d'une carte
    # publique serait renvoyé en 301 sur l'app — donc sur l'écran de connexion,
    # ce qui est exactement l'inverse de ce qu'on publie.
    return false if design_host?(request)

    true
  end

  def design_host?(request)
    request.host.to_s == (ENV["DESIGN_HOST"].presence || "design.semisto.org") ||
      request.host.to_s.start_with?("design.")
  end
end
