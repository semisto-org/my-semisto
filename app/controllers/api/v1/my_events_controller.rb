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
        # Calendrier unique (Michael, 2026-12-15) : on ne demande plus OÙ ranger
        # l'événement, il naît dans l'Agenda du hub. Il reste à choisir son pôle
        # (facultatif), prérempli par l'édition précédente ou par le projet d'où
        # l'on compose (`target_project_id`, lu parmi ceux que l'on lit).
        hq = hub.ensure_hq!(Current.user)
        previous = previous_edition(hub)
        start = start_for(params[:date])
        people = people(hq.people_candidates)
        # À l'ouverture du composer neuf : la personne courante comme
        # organisatrice et participante, si elle figure parmi les proposables.
        # « Planifier la prochaine » remplace via `prefill`.
        me = people.any? { |p| p[:id] == Current.user.id } ? [ Current.user.id ] : []

        render json: { composer: {
          hub: { id: hub.id, name: hub.name },
          hubs: Current.user.memberships.includes(:hub).map(&:hub).sort_by(&:name).map { |h| { id: h.id, name: h.name } },
          no_project: false,
          targets: [ { value: "hub", label: I18n.t("ui.cal_hub_calendar"), academy: false } ],
          target: "hub",
          poles: poles(hub),
          pole_id: prefilled_pole(hub, previous),
          starts: date_and_hour(start),
          ends: date_and_hour(start + 1.hour),
          people: people,
          organizer_ids: me,
          participant_ids: me,
          # La logistique Academy appartient aux séances d'une session, composées
          # depuis la session : l'Agenda du hub n'en a pas.
          facilitators: [],
          recurrences: recurrences,
          # « Planifier la prochaine » (v1 `next_editions#new`) : le type, le
          # titre, les organisateurs et les participants de l'édition donnée ; la
          # date reste VIDE (décision Michael), c'est au composer de la demander.
          prefill: (next_one(previous) if previous),
          **meeting_types(hub)
        } }
      end

      def edit
        recording, hub = event_and_hub
        raise ActiveRecord::RecordNotFound unless recording

        entry = recording.recordable
        current_project = recording.bucket
        series = entry.instance? && entry.series_parent ? entry.series_parent : entry
        # Calendrier unique (2026-12-15) : un événement ne change plus de projet.
        # Seule une séance Academy porte encore le sien, pour sa logistique.
        projects = current_project.academy? ? [ current_project ] : []

        render json: { event: {
          id: recording.id,
          hub_id: hub.id,
          title: recording.title,
          starts: date_and_hour(entry.starts_at),
          ends: entry.ends_at && date_and_hour(entry.ends_at),
          all_day: entry.all_day?,
          in_series: entry.instance? || entry.series?,
          # La RÈGLE de la série : « et les suivants » et « toute la série »
          # écrivent sur elle, jamais aux dates de l'occurrence (le composer y
          # reporte le décalage choisi par la personne).
          series_starts: (entry.instance? || entry.series?) ? date_and_hour(series.starts_at) : nil,
          series_ends: (entry.instance? || entry.series?) && series.ends_at ? date_and_hour(series.ends_at) : nil,
          recurrence_label: series.recurring? ? series.recurrence_label : nil,
          meeting_mode: entry.meeting_mode?,
          meeting_type_id: entry.meeting_type_id,
          organizer_ids: entry.organizer_ids,
          participant_ids: entry.participant_ids,
          # Inscriptions publiques : EventRegistrationForm#enabled (même flag
          # que « Ouvrir / Fermer les inscriptions » sur la fiche).
          public_registrations: entry.registration_form&.enabled? || false,
          # Lieu saisi, sans le lien visio (comme la fiche réunion) : le composer le réécrit en le
          # réassemblant avec `video_url`, pour ne pas effacer « Rejoindre ».
          location: venue_without_video(entry),
          video_url: entry.meeting_url,
          project_id: current_project.id,
          # Le pôle de l'événement (nul = Transversal) ; une séance Academy garde celui de sa session.
          pole_id: entry.pole_id&.to_s,
          poles: current_project.academy? ? [] : poles(hub),
          can_write: current_project.writable_by?(Current.user),
          projects: projects.map { |p| project(p) },
          people: people(current_project.people_candidates),
          # La logistique d'une activité Academy : ce que le composer v1 posait sous « Logistique (facultatif) ».
          # L'hébergement et les repas sont du texte riche (HTML assaini) ; « à emporter » une ligne par entrée.
          logistics: {
            meeting_point: entry.meeting_point.to_s,
            day_program: RichHtml.sanitized_html(entry.day_program),
            accommodation_info: RichHtml.sanitized_html(entry.accommodation_info),
            meals_info: RichHtml.sanitized_html(entry.meals_info),
            packing_list: entry.packing_list.join("\n"),
            facilitator_ids: entry.facilitator_ids
          },
          # Vide hors d'une activité Academy : ni le projet de l'événement ni ceux où la personne peut le
          # déplacer n'en sont une, l'annuaire n'a rien à faire dans la réponse.
          facilitators: projects.any?(&:academy?) ? facilitators(current_project.hub, entry.facilitator_ids) : [],
          **meeting_types(hub)
        } }
      end

      private

      # L'édition TERMINÉE, d'un type, non annulée, que ce lecteur voit et où il
      # écrit : la même condition que la v1 (`next_editions#new`), sinon rien.
      def previous_edition(hub)
        return nil if params[:next_from].blank?

        rec = Recording.visible_to(Current.user, hub).where(recordable_type: "ScheduleEntry").find_by(id: params[:next_from])
        entry = rec&.recordable
        return nil unless entry&.meeting_type && entry.meeting_ended? && !entry.cancelled? && rec.bucket.writable_by?(Current.user)

        rec
      end

      def next_one(rec)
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
      def event_and_hub
        hubs = Current.user.memberships.includes(:hub).map(&:hub)
        target = Recording.where(recordable_type: "ScheduleEntry").find_by(id: params[:id])
        return [ nil, nil ] unless target

        hubs = hubs.sort_by { |h| h.id == target.bucket&.hub_id ? 0 : 1 }
        hub = hubs.find do |h|
          Recording.visible_to(Current.user, h).where(status: %w[active archived]).exists?(target.id) &&
            !Tool.disabled_kinds_for(h).include?(target.tool_kind)
        end
        hub ? [ target, hub ] : [ nil, nil ]
      end

      # `academy` : la logistique (rendez-vous, hébergement, repas, à emporter, animateurs) ne concerne
      # que les activités Academy (v1 `schedule_entries/_form`, décision du 2026-08-01).
      # Pole stores its display string in `label` (never `name`).
      # Les pôles allumés du hub, que l'on choisit pour un événement (vide = Transversal).
      def poles(hub)
        hub.poles.where(enabled: true).order(:position, :id).map { |p| { value: p.id.to_s, label: p.label } }
      end

      def prefilled_pole(hub, previous)
        pole_id = previous&.recordable&.pole_id || previous&.bucket&.pole_id
        if pole_id.nil? && params[:target_project_id].present? && params[:target_project_id] != "hub"
          pole_id = Project.readable_in_hub(Current.user, hub).find_by(id: params[:target_project_id])&.pole_id
        end
        hub.poles.where(enabled: true).find_by(id: pole_id)&.id&.to_s
      end

      def project(p) = { value: p.id.to_s, label: p.name, pole: p.pole&.label, academy: p.academy? }

      # Les animateurs sont des CONTACTS du hub (l'annuaire Academy, plus ceux déjà choisis), comme en v1.
      def facilitators(hub, already_chosen = [])
        Contact.offerable_facilitators(hub, already_chosen).map { |c| { id: c.id, name: c.display_name } }
      end

      def people(users)
        users.select(&:human?).sort_by { |u| u.full_name.to_s.downcase }.map { |u| { id: u.id, name: u.full_name } }
      end

      def recurrences = ScheduleEntry.recurrence_options.map { |label, value| { value: value, label: label } }

      # La rangée « Type de réunion » du composer v1 : les types du hub, et la
      # phrase qui dit où ils se gèrent (avec le lien pour un admin du hub).
      def meeting_types(hub)
        admin = Current.user.memberships.find_by(hub_id: hub.id)&.admin? || false
        {
          meeting_types: hub.meeting_types.order(:name).map { |t| { id: t.id, name: t.name } },
          meeting_types_admin: admin
        }
      end

      # Date et heure telles que le composer les affiche, dans le fuseau de l'app.
      def date_and_hour(moment)
        local = moment.in_time_zone
        { date: local.to_date.iso8601, time: local.strftime("%H:%M") }
      end

      # Same strip as MeetingPageResource#lieu: the video URL lives in `location` in
      # the DB, but the composer field is the place alone.
      def venue_without_video(entry)
        place = entry.location.to_s
        join = entry.meeting_url
        place = place.sub(join, "").sub(/[\s·,;:|–-]+\z/, "") if join
        place.strip
      end
    end
  end
end
