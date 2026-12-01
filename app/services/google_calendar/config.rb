module GoogleCalendar
  # G1 Phase 14 (ISC-1082, #1172) — OÙ vivent les identifiants Google, et sont-ils
  # là ? Rien d'autre. Ce module ne parle pas à Google : il répond « suis-je
  # configuré ? » et NOMME ce qui manque. Même patron que `GoogleMeet::Config`,
  # et pour cause — c'est la MÊME configuration.
  #
  # ── LE MÊME JETON QUE MEET, ET C'EST DÉLIBÉRÉ ───────────────────────────────
  # Les trois variables lues ici sont celles de Meet (`GOOGLE_MEET_CLIENT_ID`,
  # `GOOGLE_MEET_CLIENT_SECRET`, `GOOGLE_MEET_REFRESH_TOKEN`) — un seul compte
  # (`google@semisto.org`), un seul jeton de rafraîchissement, deux droits. Le
  # préfixe `GOOGLE_MEET_*` reste alors qu'il porte désormais Calendar aussi :
  # renommer une variable d'environnement de production est un geste à panne,
  # pour un gain cosmétique (consigne explicite de l'issue #1172). Les valeurs
  # sont donc lues chez `GoogleMeet::Config`, jamais recopiées : deux lectures
  # d'`ENV` finiraient un jour par diverger.
  #
  # ── LE SCOPE, ET LE PIÈGE QUI VA AVEC ───────────────────────────────────────
  # `https://www.googleapis.com/auth/calendar.events` — et PAS `…/auth/calendar` :
  # il suffit à créer, modifier, annuler et supprimer des événements et à faire
  # partir les invitations (`sendUpdates=all`), sans donner la main sur les
  # AGENDAS eux-mêmes. Même raisonnement que le refus du compte de service
  # documenté dans `GoogleMeet::Config` : le moins de pouvoir concentré au même
  # endroit.
  #
  # Le piège : GOOGLE REMPLACE L'AUTORISATION, IL NE LA COMPLÈTE PAS. Un jeton
  # refait pour Calendar seul aurait PERDU Meet, et le bouton « Obtenir un lien
  # Google Meet » aurait cessé de marcher sans rien dire. On redemande les deux
  # scopes en une fois — marche à suivre : `Plans/GoogleCalendar.md`, qui renvoie
  # à `Plans/GoogleMeet.md` § « Ajouter un droit au jeton ».
  #
  # Le code ne peut PAS constater, avant d'appeler, qu'un jeton porte bien
  # `calendar.events` : un jeton de rafraîchissement est opaque. Ce qui se
  # constate, c'est le refus de Google — traduit par `Client#traduire` en
  # « refaire le jeton avec ce scope-ci », plutôt qu'en slug anglais.
  module Config
    # Calendar v3 : l'agenda PRINCIPAL du compte autorisé. `sendUpdates=all` est
    # posé par le client sur chaque écriture — c'est lui, et lui seul, qui fait
    # partir les invitations aux externes.
    DEFAULT_EVENTS_URL = "https://www.googleapis.com/calendar/v3/calendars/primary/events".freeze
    DEFAULT_SCOPE = "https://www.googleapis.com/auth/calendar.events".freeze
    # Le compte qui POSSÈDE les événements poussés. Affiché dans les réglages du
    # hub : qui active la bascule doit savoir de quel agenda il parle.
    ACCOUNT = "google@semisto.org".freeze

    module_function

    def client_id = GoogleMeet::Config.client_id
    def client_secret = GoogleMeet::Config.client_secret
    def refresh_token = GoogleMeet::Config.refresh_token
    def token_url = GoogleMeet::Config.token_url
    def events_url = ENV.fetch("GOOGLE_CALENDAR_EVENTS_URL", DEFAULT_EVENTS_URL)
    def scope = ENV.fetch("GOOGLE_CALENDAR_SCOPE", DEFAULT_SCOPE)
    def account = ENV.fetch("GOOGLE_CALENDAR_ACCOUNT", ACCOUNT)

    # Ce qui MANQUE, nommément — la liste part dans le message d'erreur, dans
    # l'API et dans les logs, pour qu'un diagnostic en prod tienne en une seule
    # commande (`GoogleCalendar::Config.missing`). Aucune VALEUR n'y entre : des
    # noms de variables, rien de plus. Les noms sont ceux de Meet, parce que
    # c'est la même configuration — dire `GOOGLE_CALENDAR_CLIENT_ID` enverrait
    # chercher une variable qui n'existe pas.
    def missing = GoogleMeet::Config.missing

    def available? = missing.empty?

    # L'EMPREINTE des identifiants, DÉLÉGUÉE À MEET — et c'est ce qui fait que
    # les deux modules partagent UN jeton d'accès (`GoogleMeet::TokenCache`).
    # Le jeton rendu par l'échange ne dépend pas du scope demandé au moment de
    # l'échange : il porte ce que le jeton de RAFRAÎCHISSEMENT porte. Une
    # empreinte propre à Calendar ferait donc battre le cache d'une seule entrée
    # entre les deux modules, pour deux jetons identiques.
    def fingerprint = GoogleMeet::Config.fingerprint

    # Le caviardage, partagé : ce sont les mêmes secrets.
    def caviarder(texte) = GoogleMeet::Config.caviarder(texte)
  end
end
