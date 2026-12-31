# T9 Réunions (ISC-821, #997) — LE LIEN DE VISIO d'une réunion.
#
# La façade, et les deux refus qu'elle peut opposer. Tout ce qui appelle Google
# passe par `GoogleMeet.creer_espace!` — l'écran, l'API, la console : une seule
# porte, donc un seul endroit à doubler dans les tests, et un seul endroit où
# l'absence de configuration se constate.
#
# ── Le choix d'API, et pourquoi ──────────────────────────────────────────────
# Meet REST v2 `spaces.create`, PAS Calendar `events.insert` +
# `conferenceData.createRequest`. Les deux savent fabriquer un lien Meet, mais
# la seconde ne le fait qu'EN CRÉANT un événement dans l'agenda Google du compte
# autorisé. Un espace Meet nu n'a pas cet effet de bord : il ne vit dans aucun
# agenda, il ne porte ni date ni invités, il n'est qu'une porte à laquelle on
# frappe. C'est exactement ce qu'on veut ICI : ce module fabrique UN LIEN, et
# rien d'autre.
#
# ── RENVERSEMENT, 2026-09-09 (#1172, ISA § Decisions, renversement (2)) ───────
# Ce paragraphe disait, jusqu'à cette date, quelque chose de plus fort et de
# désormais FAUX : que passer par Calendar ferait vivre la réunion « deux fois —
# une fois dans Terranova, une fois dans un agenda Google FANTÔME que personne
# ne regarde et que personne ne met à jour quand la date bouge ». L'argument
# portait tant que rien ne tenait le second exemplaire à jour. Il est tombé le
# jour où `GoogleCalendar` (#1172) s'est mis à le tenir : titre, date, lieu,
# description, participants, annulation, suppression — le miroir suit, à SENS
# UNIQUE (Terranova → Google). Ce n'est plus un fantôme, c'est un reflet.
#
# Ce qui n'a PAS bougé, et qui explique que les deux modules coexistent :
#   • Terranova reste la source de vérité. Déplacer l'heure dans Google ne
#     remonte rien — l'aller-retour est un chantier à part, non demandé ;
#   • le LIEN MEET reste fabriqué ICI, et ne se redemande JAMAIS à Calendar.
#     `conferenceData.createRequest` est interdit dans `GoogleCalendar` : le
#     lien créé par `creer_espace!` vit dans le champ Lieu de l'événement et
#     c'est CELUI-LÀ que la poussée recopie. Un seul lien, une seule vérité ;
#   • ce module ne crée toujours aucun événement d'agenda. Créer l'événement est
#     le travail de `GoogleCalendar`, gouverné par une bascule PAR HUB, ÉTEINTE
#     PAR DÉFAUT — ce qui veut dire qu'un hub qui n'a rien demandé se comporte
#     exactement comme avant le 2026-09-09.
#
# Autrement dit : le choix d'API de CE fichier reste le bon pour ce qu'il fait ;
# c'est son ARGUMENT — « Calendar, jamais, parce que fantôme » — qui a cessé
# d'être vrai. Ne pas le rétablir en « corrigeant » `GoogleCalendar`.
#
# ── Le choix d'AUTHENTIFICATION, et pourquoi ─────────────────────────────────
# Un jeton de rafraîchissement OAuth du compte `google@semisto.org`, PAS un
# compte de service en délégation de domaine : l'organisation Workspace de
# Semisto interdit la création de clés de compte de service
# (`iam.disableServiceAccountKeyCreation`), et surtout une telle clé pourrait
# agir au nom de N'IMPORTE QUEL compte du domaine, là où un jeton de
# rafraîchissement ne vaut que pour un compte et un droit. Le motif complet est
# dans `GoogleMeet::Config`.
#
# Marche à suivre d'activation et discussion complète : `Plans/GoogleMeet.md`.
# Le versant Agenda : `GoogleCalendar` et `Plans/GoogleCalendar.md`.
module GoogleMeet
  class Error < StandardError
    # Le CAVIARDAGE est ici, à la racine, et pas dans chaque `raise` : aucun
    # message d'erreur de ce module ne peut porter le secret client ni le jeton
    # de rafraîchissement, quelle que soit la couche qui l'a fabriqué et quoi
    # que Google ait recopié dans son corps de réponse. Un point de passage
    # qu'on n'oublie pas est meilleur qu'une discipline qu'on doit tenir.
    def initialize(message = nil)
      message.nil? ? super() : super(Config.caviarder(message))
    end
  end

  # La configuration n'est pas là — et ce n'est PAS une panne (T7, même patron) :
  # c'est un état de première classe, qui nomme ce qui manque.
  class NotConfigured < Error
    def initialize(missing = Config.missing)
      @missing = Array(missing)
      super("Google Meet n'est pas configuré : #{@missing.join(' · ')}")
    end

    attr_reader :missing
  end

  # Google a répondu, mais mal. Le message est celui que Google donne, borné et
  # caviardé — jamais la requête, qui porte le secret client et le jeton de
  # rafraîchissement. `code` porte le slug de refus (`invalid_grant`,
  # `PERMISSION_DENIED`…) quand Google en donne un : c'est lui qui permet de
  # traduire le refus en geste à refaire.
  class ApiError < Error
    def initialize(message = nil, code: nil)
      @code = code
      super(message)
    end

    attr_reader :code
  end

  # Le magasin du `rate_limit` de `POST /recordings/:id/meeting_link` : le cache
  # de l'app (Solid Cache en production), qu'un test remplace par une mémoire
  # (null_store en test).
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  module_function

  # Un espace Meet neuf, au nom du compte Workspace autorisé. Retourne l'URL de
  # visio (`https://meet.google.com/xxx-yyyy-zzz`).
  def creer_espace! = Client.new.creer_espace!

  # 2026-10-28 (Michael) — le code de réunion d'une URL Google Meet (`abc-defg-hij`), ou nil
  # pour tout autre lien (Zoom, Jitsi, lien Meet mal formé…).
  MEETING_CODE = %r{\Ahttps?://meet\.google\.com/([a-z]{3}-[a-z]{4}-[a-z]{3})(?:[/?#]|\z)}i
  def meeting_code(url) = url.to_s[MEETING_CODE, 1]&.downcase

  # Le nombre de personnes dans la visio, ou nil quand on ne sait pas (pas de
  # configuration, pas un lien Meet, Google injoignable ou refuse). Mis en
  # cache PRESENCE_TTL par code de réunion : dix personnes qui regardent la
  # même fiche font UNE lecture chez Google toutes les 30 s, pas dix. Une
  # erreur se met en cache aussi — on ne martèle pas Google qui refuse.
  PRESENCE_TTL = 30.seconds
  def attendees(url)
    code = meeting_code(url)
    return nil if code.nil? || !Config.available?

    Rails.cache.fetch([ "google_meet/presents", code ], expires_in: PRESENCE_TTL) do
      Client.new.participants_en_ligne(code)
    rescue Error => e
      Rails.logger.warn("[google_meet] présents illisibles pour #{code} : #{e.message}")
      nil
    end
  end
end
