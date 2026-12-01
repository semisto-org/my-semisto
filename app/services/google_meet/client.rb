module GoogleMeet
  # T9 Réunions (ISC-821) — l'appel à Google, en deux temps.
  #
  #   1. un JETON D'ACCÈS : on échange le jeton de RAFRAÎCHISSEMENT du compte
  #      `google@semisto.org` (`grant_type=refresh_token`, avec l'identifiant
  #      client OAuth et son secret) contre un jeton d'accès valable ~1 h, mis
  #      en cache le temps de sa validité (`TokenCache`). Le jeton de
  #      rafraîchissement ne vaut que pour CE compte et CE droit — c'est tout
  #      l'argument contre le compte de service, cf. `GoogleMeet::Config` ;
  #   2. un ESPACE : POST `https://meet.googleapis.com/v2/spaces`, qui rend
  #      `meetingUri`. Aucun événement d'agenda n'est créé — c'est tout l'intérêt
  #      de cette voie (cf. `GoogleMeet`, le choix d'API).
  #
  # Aucune gem : un échange de jeton, c'est un POST form-encodé, et une
  # dépendance de plus pour ça se paierait à chaque `bundle update`.
  class Client
    REFRESH_GRANT = "refresh_token".freeze
    # Le repli quand Google ne dit pas `expires_in` : sa valeur habituelle.
    DEFAULT_TTL = 3600

    # ── QUI PEUT ENTRER (ISC-1089, #1173) ──────────────────────────────────────
    #
    # Le corps de `spaces.create` était VIDE (`{}`) jusqu'au 2026-09-12, ce qui
    # laissait à l'espace la configuration par DÉFAUT de l'API Meet —
    # `accessType: TRUSTED` : les comptes de l'organisation Workspace entrent
    # directement, et TOUS LES AUTRES frappent à la porte. Or l'espace appartient
    # à `google@semisto.org`, un compte qui n'assiste JAMAIS à la réunion :
    # personne n'est là pour ouvrir. Un stagiaire, un partenaire ou quelqu'un sur
    # son compte personnel serait resté bloqué en salle d'attente — la question
    # exacte de Michael le 2026-09-09, et la réponse était « non ».
    #
    # D'où la configuration EXPLICITE, nommée ici plutôt qu'enfouie dans l'appel :
    #   • `accessType: "OPEN"` — quiconque a le lien rejoint DIRECTEMENT, sans
    #     frapper et sans hôte pour ouvrir. C'est la seule valeur cohérente avec
    #     un espace détenu par un compte absent ;
    #   • `entryPointAccess: "ALL"` — on entre depuis n'importe quel point
    #     d'entrée Meet (le web, l'app mobile, un appareil de salle), et pas
    #     seulement depuis ceux que Google possède.
    #
    # CONSÉQUENCE, et elle est assumée : LE LIEN EST LA CLÉ. Qui l'a entre. Il ne
    # se publie donc pas hors de Terranova — c'est écrit dans
    # `Plans/GoogleMeet.md`, § « Qui peut entrer ».
    CONFIG_ESPACE = { config: { accessType: "OPEN", entryPointAccess: "ALL" } }.freeze

    def initialize(transport: Transport.new)
      @transport = transport
    end

    # L'URL de visio d'un espace neuf. Lève `NotConfigured` (nommément) quand
    # les identifiants ne sont pas là, `ApiError` quand Google refuse.
    def creer_espace!
      raise NotConfigured unless Config.available?

      espace = @transport.post_json(Config.spaces_url, CONFIG_ESPACE, bearer: access_token)
      url = espace["meetingUri"].presence
      raise ApiError, "Google n'a pas renvoyé d'adresse de visio" if url.nil?

      url
    rescue ApiError => e
      # Un refus au moment de l'espace peut venir d'un jeton d'accès révoqué
      # entre-temps : on jette le cache, pour que le prochain clic reparte d'un
      # échange neuf plutôt que de rejouer un jeton mort pendant une heure.
      TokenCache.reset!
      raise traduire(e)
    end

    # 2026-10-28 (Michael) — COMBIEN DE PERSONNES SONT DANS LA VISIO, maintenant.
    #
    # Deux lectures de l'API Meet, avec le MÊME jeton et le MÊME scope que la
    # création (`meetings.space.created` couvre les enregistrements de
    # conférence des espaces que cette app a créés — doc Google,
    # `conferenceRecords.list` et `participants.list`) :
    #   1. la conférence EN COURS de l'espace : `conferenceRecords` filtré sur
    #      le code de réunion et `end_time IS NULL` ;
    #   2. ses participants qui n'en sont PAS SORTIS : `latest_end_time IS NULL`.
    # Aucune conférence en cours → 0. Un lien collé à la main (espace créé
    # ailleurs) ne remonte pas : Google ne le montre pas à cette app → 0 aussi.
    def participants_en_ligne(meeting_code)
      raise NotConfigured unless Config.available?

      jeton = access_token
      filtre = %(space.meeting_code = "#{meeting_code}" AND end_time IS NULL)
      conference = @transport.get_json(Config.conference_records_url, { filter: filtre, pageSize: 1 }, bearer: jeton)
                             .fetch("conferenceRecords", []).first
      return 0 if conference.nil?

      url = "#{Config.conference_records_url.delete_suffix('/conferenceRecords')}/#{conference['name']}/participants"
      total = 0
      page = nil
      loop do
        params = { filter: "latest_end_time IS NULL", pageSize: 250 }
        params[:pageToken] = page if page
        reponse = @transport.get_json(url, params, bearer: jeton)
        total += reponse.fetch("participants", []).size
        page = reponse["nextPageToken"].presence
        break if page.nil?
      end
      total
    rescue ApiError => e
      TokenCache.reset! if %w[invalid_grant UNAUTHENTICATED].include?(e.code)
      raise traduire(e)
    end

    private

    # L'échange jeton de rafraîchissement → jeton d'accès. Le jeton obtenu vit
    # en cache le temps de sa validité : créer trois liens dans la même heure
    # ne fait qu'UN échange.
    def access_token
      TokenCache.fetch(Config.fingerprint) do
        reponse = @transport.post_form(Config.token_url,
                                       "grant_type" => REFRESH_GRANT,
                                       "client_id" => Config.client_id,
                                       "client_secret" => Config.client_secret,
                                       "refresh_token" => Config.refresh_token)
        jeton = reponse["access_token"].presence or raise ApiError, "Google n'a pas renvoyé de jeton d'accès"
        duree = reponse["expires_in"].to_i
        [ jeton, duree.positive? ? duree : DEFAULT_TTL ]
      end
    end

    # Les refus qu'on rencontre EN VRAI, traduits en geste à refaire plutôt
    # qu'en slug anglais. Le détail de Google reste accolé — il est utile au
    # diagnostic — et il est caviardé à la racine (`GoogleMeet::Error`).
    def traduire(erreur)
      explication = case erreur.code
      when "invalid_grant"
        "le jeton de rafraîchissement Google n'est plus valable — révoqué, expiré, " \
        "ou consentement retiré. Il faut en refaire un (Plans/GoogleMeet.md, § « Refaire le jeton »)"
      when "invalid_client", "unauthorized_client"
        "l'identifiant client OAuth ou son secret ne sont pas les bons " \
        "(GOOGLE_MEET_CLIENT_ID / GOOGLE_MEET_CLIENT_SECRET)"
      when "ACCESS_TOKEN_SCOPE_INSUFFICIENT", "insufficient_scope", "PERMISSION_DENIED"
        "le jeton n'a pas le droit de créer des espaces Meet. Refaire le jeton en demandant " \
        "le scope #{Config.scope}, et vérifier que l'API Meet est activée dans le projet Google Cloud"
      # ISC-1089 (#1173) — le refus de la CONFIGURATION D'ACCÈS. Google rend
      # `INVALID_ARGUMENT` quand il ne connaît pas le champ, et
      # `FAILED_PRECONDITION` quand la politique Workspace interdit les réunions
      # ouvertes. Les deux se soignent par le même geste, et surtout : sans ce
      # message, l'échec ressemblerait à une panne alors que c'est un réglage.
      when "INVALID_ARGUMENT", "FAILED_PRECONDITION"
        "Google refuse la configuration d'accès de l'espace " \
        "(accessType=#{CONFIG_ESPACE.dig(:config, :accessType)}, " \
        "entryPointAccess=#{CONFIG_ESPACE.dig(:config, :entryPointAccess)}). " \
        "Refaire le jeton en demandant le scope #{Config.scope}, et vérifier que la console " \
        "Workspace autorise les réunions ouvertes (Plans/GoogleMeet.md, § « Qui peut entrer »)"
      end
      return erreur if explication.nil?

      ApiError.new("#{explication} · Google dit : #{erreur.message}", code: erreur.code)
    end
  end
end
