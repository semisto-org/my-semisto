class Current < ActiveSupport::CurrentAttributes
  # :impersonation — ISC-239/240 : la session d'impersonation active (superadmin
  # ayant pris l'identité d'un admin de hub). Nil hors impersonation. Résolue par
  # le concern Authentication à partir du cookie signé, et lue par le layout
  # (bandeau permanent) et par Event (annotation de l'acteur réel).
  # :member — ISC-210.5 : le membre connecté au portail My Semisto, résolu depuis
  # le cookie signé DÉDIÉ (`my_semisto_session`) par MySemisto::BaseController.
  # STRICTEMENT distinct de :user/:session (auth de l'app interne) : le portail et
  # l'app interne ne partagent NI cookie NI sujet — aucune passerelle.
  # :writable_projects — ISC-1072 (#1170) : mémo de requête de la garde
  # d'écriture (`ProjectWriteGuarded`). Une décision d'accès y est CACHÉE, jamais
  # CONSERVÉE : `CurrentAttributes` est remis à zéro à chaque requête, donc le
  # cache meurt avec elle et ne peut pas survivre à un changement d'appartenance.
  # :action_governed_elsewhere — ISC-1072 (#1170) : drapeau de bloc, posé par
  # `ProjectWriteGuarded.action_governed_elsewhere`, pour les rares gestes dont la
  # règle d'accès est écrite AILLEURS et décidée avant (le passage de phase d'un
  # design, #1059/ISC-950). Remis à zéro à chaque requête comme le reste.
  attribute :session, :hub, :user, :interface, :impersonation, :member, :writable_projects,
            :action_governed_elsewhere, :v2_links

  # :v2_links : mémo de requête de `LinkV2.contexte` (todoset lisible et outils
  # affichés, par projet). Caché le temps d'une requête, jamais conservé.

  # Web requests set :session (user derived from it); API requests set :user
  # directly from the token. Reading :user falls back to the session's user.
  def user
    super || session&.user
  end

  # ISC-201 — l'app active, dérivée du chemin par le contrôleur. Défaut : Projecto.
  def interface
    super || "projecto"
  end
end
