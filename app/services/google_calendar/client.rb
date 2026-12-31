module GoogleCalendar
  # G1 Phase 14 (ISC-1082/1083) — l'appel à Google, en deux temps.
  #
  #   1. un JETON D'ACCÈS : on échange le jeton de RAFRAÎCHISSEMENT du compte
  #      `google@semisto.org` (`grant_type=refresh_token`) contre un jeton
  #      d'accès valable ~1 h. Le cache est CELUI DE MEET
  #      (`GoogleMeet::TokenCache`, indexé par la même empreinte) : c'est le même
  #      jeton, deux caches feraient deux échanges pour rien ;
  #   2. un ÉVÉNEMENT : POST / PATCH / DELETE sur
  #      `https://www.googleapis.com/calendar/v3/calendars/primary/events`,
  #      toujours avec `sendUpdates=all` — c'est ce paramètre, et rien d'autre,
  #      qui fait que les @semisto.org voient l'événement d'office dans leur
  #      agenda Workspace et que les externes reçoivent l'invitation par e-mail.
  #      Aucun mailer maison : l'envoi est le travail de Google.
  #
  # Aucune gem Google : un POST JSON, comme pour Meet. Une dépendance de plus
  # pour ça se paierait à chaque `bundle update`.
  class Client
    REFRESH_GRANT = "refresh_token".freeze
    # Le repli quand Google ne dit pas `expires_in` : sa valeur habituelle.
    DEFAULT_TTL = 3600

    def initialize(transport: Transport.new)
      @transport = transport
    end

    # Créer l'événement. Retourne son identifiant Google.
    def creer!(payload)
      event = appel { @transport.post_json(url_evenements, payload, bearer: access_token) }
      identifier = event["id"].presence
      raise ApiError, "Google n'a pas renvoyé d'identifiant d'événement" if identifier.nil?

      identifier
    end

    # Mettre à jour l'événement. PATCH et non PUT : on n'envoie que ce qu'on
    # sait, et on n'efface pas ce que Google tient de son côté (pièces jointes
    # d'un invité, rappels personnels). Retourne l'identifiant, qui ne bouge pas.
    def mettre_a_jour!(identifier, payload)
      event = appel { @transport.patch_json(url_evenement(identifier), payload, bearer: access_token) }
      event["id"].presence || identifier
    end

    # Supprimer l'événement. `notFound` / `deleted` n'est PAS une erreur : la
    # cible a déjà disparu, ce qui est exactement l'état voulu. Un job de
    # suppression rejoué ne doit pas rougir pour ça.
    #
    # `notify: false` (le ménage des orphelins) supprime sans écrire aux invités :
    # retirer un doublon ne mérite pas un e-mail « événement annulé » à chacun.
    def supprimer!(identifier, notify: true)
      appel { @transport.delete(url_evenement(identifier, notify: notify), bearer: access_token) }
      true
    rescue ApiError => e
      return true if %w[notFound deleted NOT_FOUND].include?(e.code.to_s)

      raise
    end

    # Lister les événements de l'agenda à partir d'un instant, occurrences
    # dépliées, page par page. Lecture seule : sert au ménage des orphelins
    # (`GoogleCalendar::Orphans`), jamais au miroir.
    def list(since:)
      events = []
      page = nil
      loop do
        params = { "timeMin" => since.iso8601, "singleEvents" => "true", "maxResults" => "2500" }
        params["pageToken"] = page if page
        body = appel { @transport.get_json("#{Config.events_url}?#{URI.encode_www_form(params)}", bearer: access_token) }
        events.concat(Array(body["items"]))
        page = body["nextPageToken"].presence
        break if page.nil?
      end
      events
    end

    private

    def url_evenements = "#{Config.events_url}?sendUpdates=all"

    def url_evenement(identifier, notify: true)
      "#{Config.events_url}/#{CGI.escape(identifier.to_s)}?sendUpdates=#{notify ? "all" : "none"}"
    end

    # Le tronc commun des trois gestes : un refus au moment de l'écriture peut
    # venir d'un jeton d'accès révoqué entre-temps, on jette donc le cache pour
    # que le prochain essai reparte d'un échange neuf plutôt que de rejouer un
    # jeton mort pendant une heure. Même geste que `GoogleMeet::Client`.
    def appel
      yield
    rescue ApiError => e
      GoogleMeet::TokenCache.reset!
      raise traduire(e)
    end

    # L'échange jeton de rafraîchissement → jeton d'accès. Le cache est partagé
    # avec Meet : pousser trois événements et créer un lien de visio dans la même
    # heure ne fait qu'UN échange.
    def access_token
      GoogleMeet::TokenCache.fetch(Config.fingerprint) do
        answer = @transport.post_form(Config.token_url,
                                       "grant_type" => REFRESH_GRANT,
                                       "client_id" => Config.client_id,
                                       "client_secret" => Config.client_secret,
                                       "refresh_token" => Config.refresh_token)
        token = answer["access_token"].presence or raise ApiError, "Google n'a pas renvoyé de jeton d'accès"
        duration = answer["expires_in"].to_i
        [ token, duration.positive? ? duration : DEFAULT_TTL ]
      end
    end

    # Les refus qu'on rencontre EN VRAI, traduits en geste à refaire plutôt
    # qu'en slug anglais. Le détail de Google reste accolé — il est utile au
    # diagnostic — et il est caviardé à la racine (`GoogleCalendar::Error`).
    def traduire(error)
      explanation = case error.code
      when "invalid_grant"
        "le jeton de rafraîchissement Google n'est plus valable : révoqué, expiré, " \
        "ou consentement retiré. Il faut en refaire un (Plans/GoogleMeet.md, § « Refaire le jeton »)"
      when "invalid_client", "unauthorized_client"
        "l'identifiant client OAuth ou son secret ne sont pas les bons " \
        "(GOOGLE_MEET_CLIENT_ID / GOOGLE_MEET_CLIENT_SECRET)"
      when "ACCESS_TOKEN_SCOPE_INSUFFICIENT", "insufficient_scope", "PERMISSION_DENIED", "forbidden"
        "le jeton n'a pas le droit d'écrire dans Google Agenda. Refaire le jeton en demandant " \
        "le scope #{Config.scope} EN PLUS de celui de Meet (Google remplace l'autorisation, il ne la " \
        "complète pas, voir Plans/GoogleCalendar.md), et vérifier que l'API Calendar est activée dans le " \
        "projet Google Cloud"
      when "notFound", "NOT_FOUND"
        "l'événement n'existe plus dans l'agenda Google : il a dû être supprimé là-bas. " \
        "Le renvoi en recréera un"
      when "rateLimitExceeded", "userRateLimitExceeded", "quotaExceeded", "RESOURCE_EXHAUSTED"
        "le quota Google est atteint pour l'instant, la synchronisation se rejouera d'elle-même"
      end
      return error if explanation.nil?

      ApiError.new("#{explanation} · Google dit : #{error.message}", code: error.code)
    end
  end
end
