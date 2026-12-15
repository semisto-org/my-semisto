module Api
  module V1
    # v2 : ce que lit le composer d'événement (`/app/events/new` et
    # `/app/events/:id/edit`), jumeau des écrans v1 `calendar#new_event` et
    # `schedule_entries#edit`. Lecture pure : l'écriture passe par les portes
    # existantes, `POST /calendar/events`, `PATCH` et `DELETE
    # /recordings/{id}/schedule_entry`, qui incluent le MÊME concern
    # (`ScheduleEntryComposition`) que l'écran v1, récurrence, portée et règle
    # des occurrences détachées comprises.
    #
    # `new` lit le hub courant (X-Hub-Id, sinon celui de la session) : les
    # calendriers cibles sont ceux de `Project.calendar_targets_for`, la liste
    # du composer v1, et les personnes proposables les membres de ces projets.
    #
    # `edit` cherche l'événement dans TOUS les hubs de la personne (la couche
    # perso de la v2 n'a pas de hub courant), avec la garde d'écriture de l'API
    # (`visible_to`) ; il rend le hub trouvé, que le client passe ensuite en
    # X-Hub-Id à ses écritures.
    class MyEventsController < BaseController
      include ScheduleEntryComposition

      before_action { require_scope!(:projecto) }

      def new
        hub = Current.hub
        cibles = Project.calendar_targets_for(Current.user, hub).includes(:pole).order(:name).to_a
        precedente = edition_precedente(hub)
        demandee = (precedente ? precedente.bucket_id : params[:target_project_id]).to_s
        cible = cibles.any? { |p| p.id.to_s == demandee } ? demandee : "hub"
        debut = start_for(params[:date])
        people = personnes(cibles.flat_map(&:members).uniq)
        # À l'ouverture du composer neuf : la personne courante comme
        # organisatrice et participante, si elle figure parmi les proposables.
        # « Planifier la prochaine » remplace via `prefill`.
        moi = people.any? { |p| p[:id] == Current.user.id } ? [ Current.user.id ] : []

        render json: { composer: {
          hub: { id: hub.id, name: hub.name },
          hubs: Current.user.memberships.includes(:hub).map(&:hub).sort_by(&:name).map { |h| { id: h.id, name: h.name } },
          no_project: cibles.empty?,
          targets: [ { value: "hub", label: I18n.t("ui.cal_hub_calendar"), academy: false } ] + cibles.map { |p| projet(p) },
          target: cible,
          starts: date_et_heure(debut),
          ends: date_et_heure(debut + 1.hour),
          people: people,
          organizer_ids: moi,
          participant_ids: moi,
          # La logistique (v1 `_form`, `show_logistics`) : les animateurs proposables sont les contacts
          # de l'annuaire Academy du hub ; chaque cible dit si elle est une activité Academy (`academy`). Sans
          # aucune cible Academy, la section n'existe pas et l'annuaire ne sort pas : liste vide.
          facilitators: cibles.any?(&:academy?) ? animateurs(hub) : [],
          recurrences: recurrences,
          # « Planifier la prochaine » (v1 `next_editions#new`) : le type, le
          # titre, les organisateurs et les participants de l'édition donnée ; la
          # date reste VIDE (décision Michael), c'est au composer de la demander.
          prefill: (prochaine(precedente) if precedente),
          **types_de_reunion(hub)
        } }
      end

      def edit
        recording, hub = evenement_et_hub
        raise ActiveRecord::RecordNotFound unless recording

        entry = recording.recordable
        projet_actuel = recording.bucket
        serie = entry.instance? && entry.series_parent ? entry.series_parent : entry
        projets = ([ projet_actuel ] | Project.accessible_to(Current.user, hub).active.where(is_template: false)
                                              .where.not(kind: "builder").with_calendar.includes(:pole).order(:name).to_a).compact

        render json: { event: {
          id: recording.id,
          hub_id: hub.id,
          title: recording.title,
          starts: date_et_heure(entry.starts_at),
          ends: entry.ends_at && date_et_heure(entry.ends_at),
          all_day: entry.all_day?,
          in_series: entry.instance? || entry.series?,
          # La RÈGLE de la série : « et les suivants » et « toute la série »
          # écrivent sur elle, jamais aux dates de l'occurrence (le composer y
          # reporte le décalage choisi par la personne).
          series_starts: (entry.instance? || entry.series?) ? date_et_heure(serie.starts_at) : nil,
          series_ends: (entry.instance? || entry.series?) && serie.ends_at ? date_et_heure(serie.ends_at) : nil,
          recurrence_label: serie.recurring? ? serie.recurrence_label : nil,
          meeting_mode: entry.meeting_mode?,
          meeting_type_id: entry.meeting_type_id,
          organizer_ids: entry.organizer_ids,
          participant_ids: entry.participant_ids,
          # Inscriptions publiques : EventRegistrationForm#enabled (même flag
          # que « Ouvrir / Fermer les inscriptions » sur la fiche).
          public_registrations: entry.registration_form&.enabled? || false,
          # Lieu saisi, sans le lien visio (comme la fiche réunion) : le composer le réécrit en le
          # réassemblant avec `video_url`, pour ne pas effacer « Rejoindre ».
          location: lieu_sans_visio(entry),
          video_url: entry.meeting_url,
          project_id: projet_actuel.id,
          can_write: projet_actuel.writable_by?(Current.user),
          projects: projets.map { |p| projet(p) },
          people: personnes(projet_actuel.people_candidates),
          # La logistique d'une activité Academy : ce que le composer v1 posait sous « Logistique (facultatif) ».
          # L'hébergement et les repas sont du texte riche (HTML assaini) ; « à emporter » une ligne par entrée.
          logistics: {
            meeting_point: entry.meeting_point.to_s,
            accommodation_info: HtmlRiche.assaini(entry.accommodation_info),
            meals_info: HtmlRiche.assaini(entry.meals_info),
            packing_list: entry.packing_list.join("\n"),
            facilitator_ids: entry.facilitator_ids
          },
          # Vide hors d'une activité Academy : ni le projet de l'événement ni ceux où la personne peut le
          # déplacer n'en sont une, l'annuaire n'a rien à faire dans la réponse.
          facilitators: projets.any?(&:academy?) ? animateurs(projet_actuel.hub, entry.facilitator_ids) : [],
          **types_de_reunion(hub)
        } }
      end

      private

      # L'édition TERMINÉE, d'un type, non annulée, que ce lecteur voit et où il
      # écrit : la même condition que la v1 (`next_editions#new`), sinon rien.
      def edition_precedente(hub)
        return nil if params[:next_from].blank?

        rec = Recording.visible_to(Current.user, hub).where(recordable_type: "ScheduleEntry").find_by(id: params[:next_from])
        entry = rec&.recordable
        return nil unless entry&.meeting_type && entry.meeting_ended? && !entry.cancelled? && rec.bucket.writable_by?(Current.user)

        rec
      end

      def prochaine(rec)
        entry = rec.recordable
        {
          title: entry.meeting_type.name,
          meeting_type_id: entry.meeting_type_id,
          all_day: entry.all_day?,
          organizer_ids: entry.organizer_ids,
          participant_ids: entry.participant_ids
        }
      end

      # Le hub où la personne voit cet événement : celui de son projet d'abord.
      # Un événement jeté, d'un hub qui n'est pas le sien, ou dont l'outil
      # Calendrier est éteint dans le hub répond 404, comme un id inconnu.
      def evenement_et_hub
        hubs = Current.user.memberships.includes(:hub).map(&:hub)
        cible = Recording.where(recordable_type: "ScheduleEntry").find_by(id: params[:id])
        return [ nil, nil ] unless cible

        hubs = hubs.sort_by { |h| h.id == cible.bucket&.hub_id ? 0 : 1 }
        hub = hubs.find do |h|
          Recording.visible_to(Current.user, h).where(status: %w[active archived]).exists?(cible.id) &&
            !Tool.disabled_kinds_for(h).include?(cible.tool_kind)
        end
        hub ? [ cible, hub ] : [ nil, nil ]
      end

      # `academy` : la logistique (rendez-vous, hébergement, repas, à emporter, animateurs) ne concerne
      # que les activités Academy (v1 `schedule_entries/_form`, décision du 2026-08-01).
      # Pole stores its display string in `label` (never `name`).
      def projet(p) = { value: p.id.to_s, label: p.name, pole: p.pole&.label, academy: p.academy? }

      # Les animateurs sont des CONTACTS du hub (l'annuaire Academy, plus ceux déjà choisis), comme en v1.
      def animateurs(hub, deja_choisis = [])
        Contact.animateurs_proposables(hub, deja_choisis).map { |c| { id: c.id, name: c.display_name } }
      end

      def personnes(users)
        users.select(&:human?).sort_by { |u| u.full_name.to_s.downcase }.map { |u| { id: u.id, name: u.full_name } }
      end

      def recurrences = ScheduleEntry.recurrence_options.map { |label, value| { value: value, label: label } }

      # La rangée « Type de réunion » du composer v1 : les types du hub, et la
      # phrase qui dit où ils se gèrent (avec le lien pour un admin du hub).
      def types_de_reunion(hub)
        admin = Current.user.memberships.find_by(hub_id: hub.id)&.admin? || false
        {
          meeting_types: hub.meeting_types.order(:name).map { |t| { id: t.id, name: t.name } },
          meeting_types_admin: admin
        }
      end

      # Date et heure telles que le composer les affiche, dans le fuseau de l'app.
      def date_et_heure(moment)
        local = moment.in_time_zone
        { date: local.to_date.iso8601, time: local.strftime("%H:%M") }
      end

      # Same strip as MeetingPageResource#lieu: the video URL lives in `location` in
      # the DB, but the composer field is the place alone.
      def lieu_sans_visio(entry)
        place = entry.location.to_s
        join = entry.meeting_url
        place = place.sub(join, "").sub(/[\s·,;:|–-]+\z/, "") if join
        place.strip
      end
    end
  end
end
