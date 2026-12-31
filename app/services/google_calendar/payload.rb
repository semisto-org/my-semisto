module GoogleCalendar
  # G1 Phase 14 (ISC-1083/1087, #1172) — CE QU'ON POUSSE, et rien de plus.
  #
  # Le corps EXACT envoyé à Google, fabriqué en un seul endroit pour qu'un test
  # puisse le comparer champ par champ sans monter une requête. Ce fichier est
  # la table de correspondance Terranova → Google ; le code la suit :
  #
  #   titre du recording          → summary
  #   notes + visio + permalien   → description
  #   lieu (visio comprise)       → location
  #   starts_at / ends_at         → start/end.dateTime + timeZone du HUB
  #   all_day                     → start/end.date (fin EXCLUSIVE côté Google)
  #   organisateurs + participants→ attendees[].email
  #   annulé                      → status: "cancelled"
  #
  # ── LE FUSEAU, ET LE PIÈGE DU CONTENEUR ─────────────────────────────────────
  # Le conteneur de production tourne en `TZ=UTC`. Une heure rendue nue («  9:00 »)
  # partirait donc à Google décalée de deux heures l'été. On convertit toujours
  # par `in_time_zone(fuseau)` — le fuseau du HUB, `Europe/Brussels` par défaut
  # (colonne `hubs.timezone`) — et on joint le fuseau à côté, comme Google le
  # demande. Jamais `Date#to_time`, qui prend le fuseau du PROCESSUS.
  #
  # ── LA JOURNÉE ENTIÈRE ──────────────────────────────────────────────────────
  # Google veut `date` (et pas `dateTime`), et sa date de FIN est EXCLUSIVE :
  # une journée du 9 septembre s'écrit start 2026-09-09, end 2026-09-10. Sans le
  # +1, l'événement disparaîtrait de l'agenda des invités le matin même.
  #
  # ── `conferenceData` N'EST JAMAIS ÉMIS ──────────────────────────────────────
  # Ni `createRequest` (qui demanderait un SECOND lien Meet), ni aucune autre
  # forme. Le lien de visio existant est recopié dans `location` et rappelé dans
  # `description` : un seul lien, une seule vérité. C'est le point du
  # renversement de doctrine de cette tranche — cf. l'en-tête de `GoogleCalendar`.
  module Payload
    # Une adresse e-mail plausible. Volontairement laxiste : le filtre existe
    # pour qu'un compte sans adresse (ou avec un « — » de saisie) ne fasse pas
    # échouer le push de TOUT LE MONDE (ISC-1087), pas pour faire la police du
    # RFC 5322 — c'est Google qui tranche in fine.
    EMAIL = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/

    module_function

    # Le corps complet d'une création ou d'une mise à jour.
    def for(entry)
      recording = entry.recording
      the_timezone = timezone(entry)
      body = {
        "summary" => recording&.title.to_s.presence || "(sans titre)",
        "description" => description(entry, recording),
        "location" => entry.location.to_s.presence,
        "attendees" => attendees(entry),
        # Terranova est la source de vérité : un invité ne déplace ni ne
        # réinvite depuis Google. C'est le sens unique, écrit dans le corps.
        "guestsCanModify" => false,
        "guestsCanInviteOthers" => false,
        "status" => entry.cancelled? ? "cancelled" : "confirmed"
      }
      body.merge!(dates(entry, the_timezone))
      body.compact
    end

    # Le corps d'une ANNULATION : on ne renvoie pas toute la fiche, seulement
    # l'état. Google prévient les invités de lui-même (`sendUpdates=all`).
    def cancellation = { "status" => "cancelled" }

    # Le fuseau du HUB qui porte l'événement, `Europe/Brussels` par défaut. Pris
    # au hub et pas à la constante : l'isolation multi-hubs vaut aussi pour
    # l'heure qu'on annonce à des gens.
    def timezone(entry)
      entry.recording&.bucket&.hub&.timezone.presence || "Europe/Brussels"
    end

    def dates(entry, timezone)
      start = entry.starts_at
      return {} if start.blank?

      if entry.all_day
        first = start.in_time_zone(timezone).to_date
        last = (entry.ends_at || start).in_time_zone(timezone).to_date
        last = first if last < first
        # Fin EXCLUSIVE côté Google : +1 jour, toujours.
        { "start" => { "date" => first.to_s }, "end" => { "date" => (last + 1).to_s } }
      else
        departure = start.in_time_zone(timezone)
        arrival = (entry.ends_at || start + 1.hour).in_time_zone(timezone)
        arrival = departure + 1.hour if arrival <= departure
        {
          "start" => { "dateTime" => departure.iso8601, "timeZone" => timezone },
          "end" => { "dateTime" => arrival.iso8601, "timeZone" => timezone }
        }
      end
    end

    # La description : ce qui est écrit dans les notes, le lien de visio quand il
    # y en a un, et le PERMALIEN Terranova — pour qu'on revienne à la source
    # depuis l'agenda plutôt que d'éditer là-bas ce qui ne remontera jamais.
    def description(entry, recording)
      chunks = []
      notes = entry.notes.body&.to_plain_text.to_s.strip
      chunks << notes if notes.present?
      visio = entry.meeting_url
      chunks << "Visio : #{visio}" if visio.present?
      link = permalink(recording)
      chunks << "Dans My Semisto : #{link}" if link.present?
      chunks.join("\n\n").presence
    end

    def permalink(recording)
      return nil if recording.nil?

      host = ActionMailer::Base.default_url_options[:host].to_s.presence or return nil
      port = ActionMailer::Base.default_url_options[:port]
      protocol = host.start_with?("localhost") ? "http" : "https"
      Rails.application.routes.url_helpers.schedule_entry_url(
        recording, host: host, port: port, protocol: protocol
      )
    rescue StandardError => e
      # Un permalien est un CONFORT : il ne doit jamais empêcher l'événement de
      # partir. On journalise, et la description se passe de lui.
      Rails.logger.warn("[GoogleCalendar] permalien indisponible : #{e.class} #{e.message}")
      nil
    end

    # QUI EST INVITÉ (ISC-1087) — organisateurs et participants, et personne
    # d'autre. Quatre filtres, quatre raisons distinctes :
    #
    #   • seulement les membres du HUB qui porte l'événement — l'isolation
    #     inter-hubs vaut aussi VERS L'EXTÉRIEUR : une adresse d'un autre hub
    #     dans un `attendees` est une fuite, et Google l'enverrait vraiment ;
    #   • seulement les HUMAINS, et jamais Nova : une IA ne vient pas en réunion
    #     et n'a pas de boîte aux lettres à encombrer ;
    #   • seulement les adresses PLAUSIBLES : un compte sans e-mail est SAUTÉ,
    #     et le push des autres continue — un invité mal renseigné ne prive pas
    #     toute l'équipe de son rendez-vous ;
    #   • uniques, insensiblement à la casse : on peut être organisateur ET
    #     participant, ce qui est le cas normal, pas une anomalie.
    def attendees(entry)
      hub = entry.recording&.bucket&.hub
      return [] if hub.nil?

      members = hub.users.where(kind: "human").pluck(:id).to_set
      nova = User.nova
      people = (entry.organizers.to_a + entry.participants.to_a).uniq
      creator = entry.recording&.creator&.email_address.to_s.strip.presence
      people.filter_map { |u|
        next if u.blank? || u == nova || u.kind != "human"
        next unless members.include?(u.id)

        address = u.email_address.to_s.strip
        next unless address.match?(EMAIL)

        address
      }.uniq(&:downcase).map { |address| invitee(address, creator) }
    end

    # LA PERSONNE QUI A CRÉÉ L'ÉVÉNEMENT (demande de la coordination Academy,
    # 2026-12-15) : elle reste invitée, pour que l'événement reste dans son
    # Google Agenda, mais déjà « a accepté » : elle n'a pas à répondre à une
    # invitation qu'elle s'est envoyée elle-même.
    def invitee(address, creator)
      return { "email" => address } unless creator && address.casecmp?(creator)

      { "email" => address, "responseStatus" => "accepted" }
    end
  end
end
