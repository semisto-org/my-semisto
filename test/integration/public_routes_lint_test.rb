require "test_helper"

# ISC-319 — l'exhaustivité des surfaces publiques (la probe qu'ISC-41 attendait) :
# le test PARCOURT la table de routage et REQUÊTE chaque route sans session.
# Une route qui répond 302 → /session/new est derrière la pile interne — rien à
# déclarer. TOUT AUTRE comportement exige que son contrôleur figure dans la
# liste close ci-dessous, avec sa raison — sinon le test échoue : une surface
# publique non déclarée est un défaut (ISC-41).
#
# La détection est COMPORTEMENTALE (on émet la requête), pas une liste de
# chemins en dur qui dériverait : une route ajoutée demain est requêtée demain.
class PublicRoutesLintTest < ActionDispatch::IntegrationTest
  # Contrôleurs autorisés HORS pile interne, un à un, avec leur raison.
  #   • piles parallèles assumées : Public:: (tokens dédiés), MySemisto::
  #     (session Member), Api::V1:: (Bearer token — sa complétude a son gate) ;
  #   • skips internes déclarés : sessions/new+create, passwords (reset),
  #     ical tokenisés, path_configuration natif ;
  #   • plomberie Rails : storage signé, ingress mailbox signé, health, PWA.
  ALLOWED_PUBLIC = {
    "sessions"                    => "porte d'entrée (new/create)",
    "passwords"                   => "réinitialisation par email (jeton signé)",
    "login_codes"                 => "connexion sans mot de passe (ISC-1554) — lien 256 bits à usage unique, code borné en essais, même porte que sessions",
    "member_email_confirmations"  => "confirmation d'une adresse secondaire (2026-10-21) — jeton signé lié à l'adresse, GET = bouton, POST = geste ; même porte que sessions",
    "native"                      => "path_configuration (config app native, statique)",
    "calendar"                    => "flux iCal tokenisé (only: :ical, ISC-55)",
    "schedules"                   => "flux iCal tokenisé (ISC-170)",
    "pwa"                         => "manifest + service worker (installation)",
    "chatbot_lines"               => "webhook entrant des chatbots (#49) — token non devinable, écrit UNE ligne dans SON campfire, 404 plat sinon",
    # #1045 — l'écran d'accueil de l'équipe. Public PAR DÉCISION, et seulement
    # quand un hub a allumé l'interrupteur : éteint, chacune de ces routes rend
    # un 404 plat (`WelcomeController#require_welcome_screen`). L'exposition est
    # un arbitrage rendu par Michael pour l'onboarding du 4 septembre, à la
    # condition expresse d'être réversible d'un clic — c'est l'interrupteur, et
    # non l'écran, qui est la fonctionnalité. La liste ne se vide pas toute
    # seule par magie : une personne qui a posé son mot de passe en sort, si
    # bien que la fenêtre d'exposition se referme d'elle-même.
    "welcome"                     => "écran d'accueil de l'équipe (#1045) — public UNIQUEMENT quand un hub l'allume, 404 plat sinon, et la liste ne montre que qui n'a jamais rejoint",
    # Le serveur MCP (Claude & co.) : `/mcp` est la pile Bearer de l'API sous un
    # autre transport (401 + `WWW-Authenticate` sans jeton) ; les trois autres
    # sont la plomberie OAuth 2.1 par laquelle un client obtient ce jeton. Le
    # CONSENTEMENT (`oauth/authorizations`), lui, reste derrière la session.
    "mcp"                         => "serveur MCP — pile Bearer de l'API (ApiToken), 401 sans jeton",
    "oauth/metadata"              => "découverte OAuth (RFC 8414/9728) — métadonnées statiques, aucune donnée",
    "oauth/registrations"         => "enregistrement dynamique d'un client MCP (RFC 7591) — client_id signé, rien n'est stocké",
    "oauth/tokens"                => "échange d'un code de consentement à usage unique + PKCE contre un jeton personnel",
    %r{\Apublic/}                 => "surfaces publiques tokenisées (inscription/paiement/liens/webhook Stripe signé, ISC-41)",
    %r{\Amy_semisto/}             => "portail membre — pile de session Member dédiée (Phase 9)",
    %r{\Aapi/}                    => "API privée — pile Bearer token (gate de complétude dédié)",
    %r{\Arails/}                  => "plomberie Rails (storage signé, mailbox signé, health)",
    %r{\Aaction_mailbox/}         => "ingress Action Mailbox (signé par mot de passe d'ingress)",
    %r{\Aactive_storage/}         => "blobs/variantes par URL signée",
    %r{\Aturbo/}                  => "recede/refresh historiques Turbo (sans données)"
  }.freeze

  test "toute route hors pile interne appartient à la liste close déclarée" do
    coupables = []
    testees = 0

    Rails.application.routes.routes.each do |route|
      controller = route.defaults[:controller]
      action = route.defaults[:action]
      next if controller.blank? || action.blank?
      next if allowed?(controller) # pile parallèle/skip déclaré : rien à prouver ici

      verb = (route.verb.presence || "GET").split("|").first
      path = materialize(route)
      next if path.nil? # non constructible (glob/contrainte exotique) — rare, listé à la main si un jour

      testees += 1
      begin
        process(verb.downcase.to_sym, path)
      rescue ActionController::RoutingError, ActionController::UrlGenerationError
        next # contrainte de host/format non satisfaite ici — la route ne sert pas sur ce host
      rescue AbstractController::ActionNotFound
        next
      end

      # La signature « protégée interne » : redirection vers la porte d'entrée.
      protegee = response.redirect? && response.location.to_s.include?("/session/new")
      unless protegee
        coupables << "#{verb} #{path} → #{controller}##{action} (HTTP #{response.status})"
      end
    end

    assert_operator testees, :>, 100, "le parcours doit couvrir la table (#{testees} routes testées)"
    assert_empty coupables, <<~MSG
      #{coupables.size} route(s) répondent HORS pile d'authentification interne sans être déclarées
      (ISC-41 : toute surface publique est déclarée dans ALLOWED_PUBLIC avec sa raison) :
      #{coupables.first(20).join("\n")}
    MSG
  end

  private

  def allowed?(controller)
    ALLOWED_PUBLIC.keys.any? { |k| k.is_a?(Regexp) ? controller.match?(k) : controller == k }
  end

  # Construit un chemin concret : chaque segment dynamique reçoit une valeur
  # factice — l'objectif n'est pas de trouver l'objet (404 attendu APRÈS la
  # garde), mais d'exercer la pile d'authentification, qui court AVANT le find.
  def materialize(route)
    spec = route.path.spec.to_s.sub("(.:format)", "")
    return nil if spec.include?("*") # glob
    path = spec.gsub(/:[a-z_]+/) { |seg| seg == ":id" ? "999999" : "x" }
    path.presence
  end
end
