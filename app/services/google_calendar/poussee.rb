module GoogleCalendar
  # G1 Phase 14 (ISC-1083/1084, #1172) — LA POUSSÉE D'UN ÉVÉNEMENT, et ses gardes.
  #
  # Trois gestes (pousser, annuler, supprimer), un seul chemin gardé. L'ordre des
  # refus n'est pas décoratif :
  #
  #   1. L'entrée est-elle POUSSABLE ? Un parent de série ne l'est jamais — on
  #      pousse une OCCURRENCE PAR INSTANCE, jamais une `RRULE` (ISC-1084).
  #      Terranova est la source de vérité de la récurrence ; pousser la règle
  #      rendrait la modification d'une occurrence unique inextricable, parce
  #      que Google et Terranova détacheraient les exceptions chacun de son côté.
  #      Une entrée non composée (sans recording) ne l'est pas non plus : sans
  #      recording, pas de hub, donc pas de bascule à consulter.
  #   2. La BASCULE DU HUB est-elle allumée ? Éteinte, rien ne part — et c'est
  #      la garantie de non-régression de toute la tranche.
  #   3. La CONFIGURATION est-elle là ? Absente, `NotConfigured` nomme ce qui
  #      manque, et le job jette la tâche plutôt que de la rejouer en boucle.
  #
  # L'ÉCRITURE DE L'IDENTIFIANT passe par `update_columns` : écrire
  # `google_event_id` avec les callbacks relancerait une poussée, qui
  # réécrirait l'identifiant, qui relancerait une poussée. Le miroir ne se
  # regarde pas lui-même.
  class Poussee
    def initialize(entry, client: Client.new)
      @entry = entry
      @client = client
    end

    # Créer ou mettre à jour — c'est `google_event_id` qui tranche, et c'est ce
    # qui rend l'opération IDEMPOTENTE : deux poussées font un seul événement
    # Google, jamais deux réunions à la même heure dans l'agenda de tout le monde.
    #
    # DUPLICATE INVITATIONS (2026-11-11). Creating an event enqueues up to three
    # pushes at once (the new recording, the participants, the organizers), and
    # Solid Queue runs them on parallel threads. Each one used to read a blank
    # `google_event_id` and POST, so Google created one event per job and every
    # guest got one invitation per event. Two guards now:
    #   • the row is LOCKED and RELOADED before deciding between POST and PATCH,
    #     so the second push sees the id written by the first one;
    #   • `skip_unchanged:` (used by the job) skips a PATCH whose body is exactly
    #     what was last sent, because `sendUpdates=all` would still mail every
    #     guest an "updated invitation" for nothing. The manual « Renvoyer »
    #     button never skips: it is there to force a resend.
    def pousser!(skip_unchanged: false)
      return nil unless poussable?

      garder!
      @entry.with_lock do
        # Un événement ANNULÉ qui n'a jamais eu de jumeau Google n'en reçoit pas
        # un maintenant : créer un événement pour l'annoncer mort remplirait les
        # agendas de fantômes barrés que personne n'a jamais vus vivants.
        next nil if @entry.cancelled? && @entry.google_event_id.blank?

        corps = Payload.for(@entry)
        existant = @entry.google_event_id.presence
        next existant if existant && skip_unchanged && PushedDigest.same?(@entry, existant, corps)

        identifiant = if existant
          @client.mettre_a_jour!(existant, corps)
        else
          @client.creer!(corps)
        end
        reussite!(identifiant)
        PushedDigest.store!(@entry, identifiant, corps)
        identifiant
      end
    rescue ApiError => e
      echec!(e)
      raise
    end

    # ANNULER côté Google — l'événement reste dans l'agenda des invités, barré,
    # et Google les prévient. Sans jumeau Google, il n'y a rien à annuler.
    def annuler!
      return nil unless poussable?

      garder!
      return nil if @entry.google_event_id.blank?

      @client.mettre_a_jour!(@entry.google_event_id, Payload.cancellation)
      reussite!(@entry.google_event_id)
      PushedDigest.forget!(@entry)
      @entry.google_event_id
    rescue ApiError => e
      echec!(e)
      raise
    end

    # SUPPRIMER — la corbeille Terranova retire l'événement de l'agenda de tout
    # le monde. L'identifiant est oublié : si l'entrée revient de la corbeille,
    # la prochaine poussée recrée un événement neuf plutôt que d'écrire dans un
    # identifiant que Google ne connaît plus.
    def supprimer!
      return nil unless poussable?

      garder!
      identifiant = @entry.google_event_id
      return nil if identifiant.blank?

      @client.supprimer!(identifiant)
      @entry.update_columns(google_event_id: nil, google_sync_failed_at: nil, google_sync_error: nil)
      PushedDigest.forget!(@entry)
      true
    rescue ApiError => e
      echec!(e)
      raise
    end

    private

    # Poussable : une entrée composée, qui n'est pas la RÈGLE d'une série.
    def poussable? = @entry.recording.present? && !@entry.series?

    def hub = @entry.recording&.bucket&.hub

    def garder!
      raise Disabled unless GoogleCalendarSync.enabled?(hub)
      raise NotConfigured unless Config.available?
    end

    def reussite!(identifiant)
      @entry.update_columns(google_event_id: identifiant,
                            google_sync_failed_at: nil,
                            google_sync_error: nil)
    end

    # L'ÉCHEC EST ÉCRIT, pas avalé : c'est lui qui permet à la fiche de dire
    # « la synchronisation Google a échoué » et le geste à refaire, en français
    # (ISC-1085). Le message est déjà caviardé à la racine du module ; il est
    # borné pour tenir dans une colonne et dans un bandeau. Le `code` part dans
    # le log, jamais à l'écran sous forme de slug anglais (ISC-1087).
    def echec!(erreur)
      Rails.logger.warn("[GoogleCalendar] refus de Google (code=#{erreur.code.inspect}) : #{erreur.message}")
      @entry.update_columns(google_sync_failed_at: Time.current,
                            google_sync_error: erreur.message.to_s.truncate(250))
    end
  end
end
