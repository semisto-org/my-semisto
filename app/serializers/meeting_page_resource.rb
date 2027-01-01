# v2 : la page d'une réunion en lecture (`GET /api/v1/my/meetings/:id`). Même
# lecture que l'écran v1 `schedule_entries#show` ; hors mode réunion, comme à
# l'écran, ni ordre du jour, ni statut, ni compte rendu. Le texte riche sort par
# `RichText#to_s` : le rendu ActionText, ASSAINI, pour tout client (jeton compris).
class MeetingPageResource
  HELPERS = ApplicationController.helpers
  URLS = Rails.application.routes.url_helpers
  GOOGLE_LABELS = { "synced" => "google_calendar.etat_synchronise", "pending" => "google_calendar.etat_en_attente", "failed" => "google_calendar.etat_echec" }.freeze

  class << self
    # `paragraphs` : le texte découpé sur ses lignes vides, prêt à rendre en
    # `<p>`. `by_hand` : une personne l'a corrigé (et la routine n'y touche plus).
    def digest(entry)
      return nil unless entry.recap_summary?

      { text: entry.recap_summary,
        paragraphs: entry.recap_summary.split(/\n\s*\n/).map(&:strip).reject(&:empty?),
        by_hand: entry.recap_summary_by_hand?,
        edited_by: (entry.recap_summary_edited_by&.display_name if entry.recap_summary_by_hand?),
        written_at: entry.recap_summary_at&.iso8601 }
    end

    def call(recording, viewer:)
      entry = recording.recordable
      project = recording.bucket
      meeting = entry.meeting_mode?
      written = project&.writable_by?(viewer) ? true : false
      organized = meeting && written && entry.actionable_by?(viewer) ? true : false
      # Notes et tâches : ouvertes à quiconque ÉCRIT au projet (D2, #1204), sauf
      # sur un événement annulé où l'éditeur et l'ajout disparaissent (ISC-1041).
      holds = written && !entry.cancelled?
      {
        id: recording.id,
        title: recording.title,
        url_v1: "/schedule_entries/#{recording.id}",
        project: project && { id: project.id, name: project.name, url: "/app/projects/#{project.id}" },
        when_label: HELPERS.schedule_entry_when(entry).presence,
        # Brussels calendar day of the start (ISO 8601); the v2 Page fact hides
        # for events on or after 2026-11-01 (legacy document page kept before).
        starts_at: entry.starts_at&.iso8601,
        location: location(entry),
        # #381 : le lieu de formation du projet (activité Academy), quand il a des
        # coordonnées. Le seul endroit d'où la carte du panneau Agenda tire un point :
        # aucun géocodage. Toujours du hub du projet (isolation stricte).
        training_location: training_venue(project),
        video_url: (entry.meeting_url if entry.joinable?),
        # « Obtenir un lien Google Meet » (v1 `_details`, ISC-821) : offert à
        # quiconque voit l'événement (`can_create_meeting_link?`), tant qu'il n'a
        # pas de lien, n'est ni annulé ni terminé. Jamais automatique : c'est un
        # bouton. `available` dit si Google est branché (sinon le bouton se
        # montre éteint, avec la raison).
        meeting_link_offer: offers_video(entry, viewer),
        # « N en ligne » à côté de « Rejoindre » (v1 `_meet_presence`) : vrai
        # seulement pendant le créneau d'une réunion qui a un lien Google Meet,
        # Google branché. Le nombre se lit à part
        # (`GET /my/meetings/:id/meet_presence`), relu toutes les 30 s.
        meet_presence: entry.joinable? && GoogleMeet::Config.available? && entry.meet_presence_window?,
        notes_html: (entry.notes.to_s if entry.notes.present? && entry.notes.to_plain_text.strip.present?),
        cancelled: entry.cancelled? ? { reason: entry.cancellation_reason.presence, by: entry.cancelled_by&.display_name } : nil,
        meeting_mode: meeting,
        # Les gestes d'organisateur (démarrer, terminer, tenir l'ordre du jour) :
        # la garde du modèle (`organized_by?`) ET le droit d'écrire au projet.
        can_organize: organized,
        can_write: holds,
        # « Cette réunion a eu lieu » (v1 `meeting_held`) : le rattrapage d'un
        # événement passé que personne n'a démarré, aux organisateurs, sur un
        # événement non annulé. `held_defaults` préremplit le début et la fin
        # réels (les horaires prévus, en heure locale `AAAA-MM-JJThh:mm`).
        can_record_past_meeting: (organized && !entry.cancelled? && entry.can_record_past_meeting? ? true : false),
        held_defaults: (planned_schedules(entry) if organized && !entry.cancelled? && entry.can_record_past_meeting?),
        # « Cette réunion n'a pas eu lieu » : aux organisateurs et aux admins du
        # hub, sur une réunion démarrée ou terminée, non annulée.
        can_reset_meeting: (meeting && !entry.cancelled? && entry.can_reset_meeting? && entry.meeting_resettable_by?(viewer) ? true : false),
        # « Reprendre la réunion » : même public, sur une réunion terminée.
        can_resume_meeting: (meeting && !entry.cancelled? && entry.can_resume_meeting? && entry.meeting_resettable_by?(viewer) ? true : false),
        status: (status(entry) if meeting),
        # L'horloge de la réunion (v1 `meeting-clock`, bandeau « En réunion
        # depuis … ») : l'instant du démarrage, la durée prévue de l'événement
        # (le seuil orange à cinq minutes, rouge au-delà). Sans heure de fin,
        # pas de seuil.
        started_at: (entry.meeting_started_at&.iso8601 if meeting && entry.meeting_running?),
        planned_minutes: (entry.event_duration_minutes if meeting && entry.meeting_running?),
        type: entry.meeting_type&.then { |t| { id: t.id, name: t.name, url: "/app/meetings/types/#{t.id}" } },
        previous: (neighbour(entry.previous_meeting(viewer)) if meeting),
        next: (neighbour(entry.next_meeting(viewer)) if meeting),
        organizers: entry.organizers.map(&:display_name),
        participants: entry.participants.map(&:display_name),
        participant_ids: entry.participants.map(&:id),
        attendees: entry.attended_users.map(&:display_name),
        agenda: meeting ? agenda(entry, holds) : [],
        # « Planifier la prochaine » (v1 `next_editions#new`) : offert à qui écrit
        # au projet sur une réunion TERMINÉE d'un type, non annulée. Le composer
        # (`/app/events/new?next_from=`) se préremplit de cette édition, date vide.
        next_edition: (next_edition(recording, entry, viewer) if holds),
        # Porteur d'un point : organisateurs et participants de CETTE réunion
        # (pas tout le projet ni l'annuaire du hub).
        owner_options: organized ? point_holders(entry) : [],
        # Les personnes à qui confier une tâche : les humains du hub (`assign!`).
        people: holds ? entry.designatable_people.map { |u| { id: u.id, name: u.display_name } } : [],
        meeting_notes: entry.meeting_notes.includes(:user, :rich_text_body).select(&:content?).map { |n| note(n, viewer) },
        my_note: (my_note(entry, viewer) if holds),
        actions: entry.meeting_actions.includes(:owner, :created_by, todo_recording: %i[recordable bucket parent]).map { |a| action(a, viewer) },
        # Les décisions consignées en séance (Michael, 2026-12-17), de l'événement.
        decisions: entry.meeting_decisions.includes(:created_by).map { |d| decision(d) },
        task_targets: (targets(viewer, project) if holds),
        # Le compte rendu se lit dès qu'il existe, réunion à venir, en cours ou
        # terminée, comme en v1 (`show` l.339/412 : `_details`, `skip_minutes:
        # meeting_ended?`). Le lien public l'accompagne pour qui écrit au projet,
        # sauf sur une réunion TERMINÉE, dont la section du compte rendu
        # (`minutes_gestures`) le porte.
        minutes: (minutes(recording, entry, written: written, with_link: !(meeting && entry.meeting_ended?)) if entry.minutes?),
        # Le RÉSUMÉ du compte rendu (~150 mots, Michael 2026-12-16) : en tête de
        # la page et dans le panneau de l'Agenda. Écrit par la routine
        # quotidienne ou par Nova, corrigeable par qui écrit au projet.
        recap_summary: (digest(entry) if meeting && entry.minutes? && entry.recap_summary?),
        can_edit_summary: (meeting && written && entry.minutes? ? true : false),
        # Les gestes du compte rendu, une fois la réunion terminée (v1
        # `minutes/_section`) : l'écrire ou le retoucher (quiconque écrit au
        # projet), le demander à Nova (`minutes_requestable_by?`), re-prévenir les
        # participants (organisateurs, sur un compte rendu de Nova). Les gardes
        # restent au modèle ; ceci n'est que l'affordance.
        minutes_gestures: (minutes_actions(recording, viewer) if meeting && written && entry.meeting_ended?),
        # « Regénérer le résumé » (v1 `_menu`) : une surface de réunion, pour les
        # organisateurs, quand un compte rendu existe (la garde est celle de
        # `POST /recordings/:id/recap_summary`).
        can_regenerate_summary: (meeting && entry.minutes? && entry.actionable_by?(viewer) ? true : false),
        # La ligne sous le titre (v1 `show`) : « Ajouté par », masqué pendant la
        # réunion, la récurrence, et l'heure de fin d'une réunion terminée.
        # `created_at` : date et heure de création de l'événement (pied de page v2).
        creator: (recording.creator&.display_name unless entry.meeting_running?),
        created_at: recording.created_at&.iso8601,
        recurrence_label: (entry.recurrence_label if entry.recurring?),
        ended_times: (HELPERS.meeting_ended_times(entry) if meeting && entry.meeting_ended?),
        # Les liens utiles du type, lus en mode réunion seulement (ISC-1257).
        type_links: meeting && entry.meeting_type ? entry.meeting_type.links.map { |l| Api::V1::MeetingTypeLinksController.serialize(l) } : [],
        # « La dernière fois » : le même calcul que l'écran (`MeetingRecap`),
        # borné à ce que CE lecteur voit. La reprise s'offre à qui écrit au projet.
        last_time: last_time(entry, viewer, holds),
        # Le transcript en lecture (v1 `transcripts/_stream`) : son état, ses
        # voix ; les répliques se lisent par `GET /recordings/:id/transcript`.
        transcript: (transcript(entry, recording, viewer, project) if meeting && !entry.cancelled? && (entry.meeting_ended? || entry.meeting_transcript)),
        # Les séparateurs « Pendant / Après la réunion » du fil se dérivent des
        # horodatages, comme en v1.
        thread_separators: HELPERS.meeting_thread_separators(entry).map { |sep| { label: sep[:label], at: sep[:at].iso8601(3) } },
        # Les propositions de points (v1 `agenda_proposals/_section`), en mode
        # réunion : rendues s'il y en a ou si ce lecteur peut proposer.
        proposals: (proposals(entry, viewer) if meeting),
        # La fiche d'un ÉVÉNEMENT (v1 `_details` et `_menu`, hors mode réunion
        # comme en réunion) : le fichier .ics, l'état de la synchro Google, la
        # page de l'événement (l'ouvrir, ou la créer pour qui écrit au projet) et
        # les inscriptions publiques, à qui écrit au projet seulement (#226).
        event: event(recording, entry, written, viewer),
        # « Remplir les timesheets » / « Corriger les heures » (v1
        # `group_timesheets`, #1140, ISC-1449) : aux organisateurs, une fois la
        # réunion derrière nous. La modale se prégarnit de ce bloc ; l'envoi
        # passe par `POST` (premier pointage) ou `PATCH` (correction) sur
        # `/recordings/:id/timesheets`.
        group_timesheet: (group_sheets(recording, entry, viewer) if written),
        # « Heures pointées » (v1 `timesheets/_section` et, après la réunion,
        # `_participants_stream`, ISC-1457→1459) : en LECTURE, pour tout lecteur
        # de la fiche, comme à l'écran.
        timesheets: clocked_hours(entry, viewer)
        # Le fil hérité de la spine (v1 `shared/comment_thread`), ouvert même sur
        # une réunion annulée (c'est là qu'on discute du report), fermé à qui ne
        # fait que lire le projet et sur un fil clos ; les boosts et les abonnés.
      }.merge(RecordingThreadFields.call(recording, viewer: viewer, writable: written))
    end

    private

    def event(recording, entry, written, viewer)
      page = entry.page&.recording
      google = entry.google_sync_state
      {
        ics_url: URLS.ical_schedule_entry_path(recording),
        google_sync: (google == "off" ? nil : { state: google, label: I18n.t(GOOGLE_LABELS.fetch(google)), url: entry.google_sync_url }),
        # « Page : <titre> » et l'extrait de 140 caractères de la v1 `_details`.
        page: page && { id: page.id, title: page.title, url: "/app/projects/#{page.bucket_id}/documents/document/#{page.id}", excerpt: excerpt(page) },
        can_create_page: written && page.nil?,
        registrations: (registrations(recording, entry) if written),
        logistics: logistics(entry, recording.bucket),
        # « Annuler l'événement… » / « Rétablir l'événement » (v1
        # `_cancel_gesture`) : les droits de Modifier, rien sur un parent de
        # série ; l'affordance suit la garde du modèle (ni en cours, ni terminé).
        can_cancel: written && !entry.cancelled? && !entry.series? && !entry.meeting_running? && !entry.meeting_ended?,
        can_reinstate: written && entry.cancelled?,
        # « Renvoyer vers Google Agenda » (v1 `_menu`) : la bascule du hub
        # allumée, aux organisateurs seulement.
        can_resync_google: written && GoogleCalendarSync.enabled?(entry.google_sync_hub) && entry.actionable_by?(viewer),
        # « Activer / Désactiver le mode réunion » (v1 `_menu`, ISC-1255) : aux
        # organisateurs, jamais pendant la réunion. `meeting_data` dit s'il y a
        # de la matière à masquer (ordre du jour, transcript, compte rendu) :
        # la confirmation ne se pose que dans ce cas, dans le sens « désactiver ».
        can_toggle_meeting_mode: written && !entry.meeting_running? && entry.actionable_by?(viewer),
        meeting_data: entry.meeting_data?,
        # « Supprimer » (··· Organisation) : organisateurs désignés (ou le
        # repli `organized_by?`) et créateur·ice, plus le droit d'écrire au
        # projet. Pas à tout qui écrit seulement. Sur une série ou une
        # occurrence, la portée se choisit (`in_series`).
        can_delete: written && (entry.organized_by?(viewer) || recording.creator_id == viewer.id),
        in_series: entry.instance? || entry.series?,
        # Le reste du ··· de la fiche (v1 `shared/_recording_management`) : déplacer
        # vers un autre projet (GET /my/meetings/:id/move_targets, offert quand il y
        # a une destination ; il n'y a pas de « Copier » : la v1 n'en offre pas pour
        # un événement, `Recording#copyable?`), archiver et désarchiver, mettre en
        # avant sur la page du projet, et la
        # ligne « qui a été prévenu ».
        # Calendrier unique (2026-12-15) : un événement ne change plus de projet,
        # tous vivent dans l'Agenda du hub (les séances Academy restent dans leur session).
        can_move: false,
        archived: recording.status == "archived",
        can_archive: written,
        spotlighted: recording.spotlighted?,
        can_spotlight: !recording.spotlighted? && recording.spotlightable_by?(viewer),
        can_unspotlight: recording.spotlighted? && recording.spotlight_manageable_by?(viewer),
        notified: recording.notified_users.map(&:display_name)
      }
    end

    # Le bloc de la modale « Pointer les heures » : les mêmes défauts que la v1
    # (`GroupTimesheetsController#new` et `#prefill_from_rows`), pour
    # que l'écran React n'invente aucune règle.
    def group_sheets(recording, entry, viewer)
      return nil unless entry.group_timesheets_available?

      # :group (organisateurs, admins du hub) ou :self (un participant, sa
      # ligne seule) : la même modale, bornée à la personne en :self.
      reach = entry.group_timesheet_scope_for(viewer) or return nil
      project = recording.bucket
      rows = entry.group_timesheets_logged.to_a.uniq(&:user_id)
      rows = rows.select { |l| l.user_id == viewer.id } if reach == :self
      by_person = rows.index_by(&:user_id)
      correction = rows.any?
      hours = rows.map(&:hours).uniq
      notes = rows.map { |l| l.description.to_s }.uniq
      defaults = entry.group_timesheet_default_ids.to_set
      people = reach == :self ? [ viewer ] : entry.group_timesheet_people
      {
        scope: reach.to_s,
        project_name: project.name,
        tracking_enabled: project.time_tracking_enabled?,
        can_open_settings: project.hub.memberships.exists?(user_id: viewer.id, role: "admin"),
        day_label: I18n.l(entry.group_timesheet_day, format: :long_with_weekday),
        correction: correction,
        hours: (correction ? (hours.one? ? hours.first.to_f : nil) : entry.group_timesheet_hours),
        note: (correction && notes.one? ? notes.first : entry.group_timesheet_default_note),
        note_max: Timesheet::NOTE_MAX,
        people: people.map do |u|
          row = by_person[u.id]
          {
            id: u.id,
            name: u.display_name,
            logged: row.present?,
            checked: reach == :self || (correction ? row.present? : defaults.include?(u.id)),
            kilometers: row ? row.kilometers.to_i : 0,
            billable: row ? row.billable? : true,
            beyond_package: row ? row.beyond_package? : false
          }
        end
      }
    end

    # Deux ensembles, JAMAIS mélangés : les lignes RATTACHÉES (un fait, le seul
    # ensemble que le total additionne) et les PRÉSUMÉES (même projet, même
    # jour, rattachées à rien : une hypothèse). Réunion TERMINÉE : les
    # rattachées vivent sur la ligne de chaque personne (`people`), la section
    # ne garde que les présumées. Les lignes viennent de `Recording.visible_to`
    # du projet déjà ouvert : rien ne sort de ce projet. Même règle de rendu que
    # la v1 : la section se tait sur un événement à venir qui ne porte rien.
    def clocked_hours(entry, viewer)
      after = entry.meeting_ended?
      attached = entry.attached_timesheets.to_a
      presumed = entry.presumed_timesheets.to_a
      visible = after ? presumed.any? : (attached.any? || presumed.any? || entry.meeting_past?)
      return nil unless visible || after

      {
        section: visible,
        linked_in_participants: after,
        linked: (after ? [] : attached.map { |t| hours_row(t, viewer, entry) }),
        presumed: presumed.map { |t| hours_row(t, viewer, entry) },
        count: attached.size,
        hours_label: HELPERS.hours_label(attached.sum(&:hours)),
        total_label: (I18n.t("event_timesheets.compte", count: attached.size, hours: HELPERS.hours_label(attached.sum(&:hours))) if attached.any?),
        presumed_hint: (I18n.t("event_timesheets.presumees_aide", count: presumed.size) if presumed.any?),
        delete_hint: I18n.t("event_timesheets.suppression_aide"),
        people: (after ? people_and_hours(entry, attached, viewer) : [])
      }
    end

    # La ligne de chaque personne après la réunion (v1 `_participants_stream`) :
    # invités, puis ceux « aussi là » (vus pendant, ou qui ont pointé sans être
    # de la liste).
    def people_and_hours(entry, attached, viewer)
      by_person = attached.group_by(&:user_id)
      organization_ids = entry.organizers.map(&:id)
      guests = (entry.organizers.to_a + entry.participants.to_a).uniq
      seen = entry.attended_users.pluck(:id)
      also = User.where(id: (seen + by_person.keys).uniq - guests.map(&:id)).by_name.to_a
      (guests.map { |u| [ u, true ] } + also.map { |u| [ u, false ] }).map do |u, guest|
        {
          user_id: u.id,
          name: u.display_name,
          invited: guest,
          organizer: organization_ids.include?(u.id),
          attended: seen.include?(u.id),
          timesheets: (by_person[u.id] || []).map { |t| hours_row(t, viewer, entry) }
        }
      end
    end

    def hours_row(sheet, viewer, entry)
      {
        id: sheet.recording.id,
        user_id: sheet.user_id,
        who: sheet.user.display_name,
        date_label: I18n.l(sheet.worked_on, format: :long_day),
        worked_on: sheet.worked_on.iso8601,
        on_event_day: sheet.worked_on == entry.starts_at.to_date,
        note: sheet.description.presence,
        hours: sheet.hours.to_f,
        hours_label: HELPERS.hours_label(sheet.hours),
        nature: sheet.billable? ? (sheet.beyond_package? ? "beyond_package" : "billable") : "volunteer",
        nature_label: sheet.billable? ? (sheet.beyond_package? ? I18n.t("ui.facturable_hors_forfait") : I18n.t("ui.facturable")) : I18n.t("ui.benevole"),
        kilometers: sheet.kilometers.to_i,
        kilometers_label: (I18n.t("ui.n_kilometres", count: sheet.kilometers) if sheet.kilometers.to_i.positive?),
        mine: sheet.user_id == viewer.id
      }
    end

    def excerpt(page)
      text = page.recordable.try(:body)&.to_plain_text.to_s.strip
      text.presence && text.truncate(140)
    end

    # La logistique d'une activité Academy (v1 `_details`), ailleurs rien.
    def logistics(entry, project)
      return nil unless project&.academy? && entry.logistics?

      {
        meeting_point: entry.meeting_point.presence,
        day_program_html: (entry.day_program.to_s if entry.day_program.body.present?),
        accommodation_html: (entry.accommodation_info.to_s if entry.accommodation_info.body.present?),
        meals_html: (entry.meals_info.to_s if entry.meals_info.body.present?),
        packing_list: entry.packing_list,
        facilitators: entry.facilitators.map(&:display_name)
      }
    end

    # Les inscriptions publiques (v1 `registrations/_section` et `_menu`) : leur
    # état et leur nombre, la page de pointage, ou l'offre de les ouvrir.
    # Même flag que la case « Inscriptions publiques » du composer
    # (`public_registrations` / EventRegistrationForm#enabled) : le bandeau
    # (ouvertes ou fermées) ne sort que si le formulaire est activé ; désactivé,
    # on ne propose plus « Ouvrir » ici (le composer le rallume).
    def registrations(recording, entry)
      hub = recording.bucket.hub_id
      form = entry.registration_form
      return { form: false, can_open: !entry.cancelled? } unless form
      return { form: false, can_open: false } unless form.enabled?

      reason = form.closed_reason
      {
        form: true,
        open: form.open?,
        status_label: reason ? I18n.t("event_registrations.section.closed.#{reason}") : I18n.t("event_registrations.section.open"),
        count: form.active_registrations.count,
        url: "/app/events/#{recording.id}/registrations?hub=#{hub}"
      }
    end

    def status(entry)
      return "running" if entry.meeting_running?
      return "ended" if entry.meeting_ended?

      "upcoming"
    end

    def offers_video(entry, viewer)
      return nil unless entry.can_create_meeting_link?(viewer)
      return nil if entry.cancelled? || entry.meeting_ended? || entry.meeting_url.present?

      { available: GoogleMeet::Config.available? }
    end

    # Le lieu de formation rattaché au projet (`projects.training_location_id`), s'il
    # est du MÊME hub que le projet et porte une latitude et une longitude. Ce que
    # l'écran des infos pratiques montre déjà aux participants (nom, adresse), plus
    # le point ; null sinon, jamais un bloc vide.
    def training_venue(project)
      place = project&.training_location
      return nil unless place && place.hub_id == project.hub_id && place.coordinates?

      { name: place.name, address: place.address.presence, latitude: place.latitude.to_f, longitude: place.longitude.to_f }
    end

    # Le lien visio est dérivé du lieu : il n'apparaît pas deux fois (v1 `_details`).
    def location(entry)
      place = entry.location.to_s
      join = entry.meeting_url
      place = place.sub(join, "").sub(/[\s·,;:|–-]+\z/, "") if join
      place.strip.presence
    end

    def neighbour(other)
      rec = other&.recording
      return nil unless rec

      { id: rec.id, title: rec.title, date_label: date(other.starts_at), url: "/app/meetings/#{rec.id}" }
    end

    # Comme la v1 (`show.html.erb`, ISC-1450) : réservé au mode réunion ; si la
    # prochaine édition (visible de ce lecteur, après celle-ci) existe, on la
    # nomme (`known`) au lieu de proposer d'en planifier une autre.
    def next_edition(recording, entry, viewer)
      return nil unless entry.meeting_mode? && entry.meeting_type && entry.meeting_ended? && !entry.cancelled?

      following = entry.next_meeting(viewer)
      known = following if following&.starts_at && entry.starts_at && following.starts_at > entry.starts_at
      {
        hub_id: recording.bucket.hub_id,
        project_id: recording.bucket_id,
        hint: I18n.t("meeting_next.hint", type: entry.meeting_type.name),
        known: (known&.recording && { date_label: I18n.l(known.starts_at.to_date, format: :long_with_weekday), url: "/app/meetings/#{known.recording.id}" })
      }
    end

    # Organizers and participants of this meeting (uniq by id), for the point-owner picker.
    def point_holders(entry)
      (entry.organizers.to_a + entry.participants.to_a).uniq(&:id).sort_by(&:display_name).map { |u| { id: u.id, name: u.display_name } }
    end

    def postponed_to_label(item)
      target = item.postponed_proposal&.schedule_entry
      return nil unless target&.starts_at

      { date: I18n.l(target.starts_at.to_date, format: :long), url: target.recording && "/app/meetings/#{target.recording.id}" }
    end

    def agenda(entry, holds)
      entry.agenda_items.includes(:owner, :rich_text_description, note: :rich_text_body, slide_deck: [ :uploaded_by, :moved_by, :projector, { files_attachments: :blob } ]).map do |item|
        {
          id: item.id,
          kind: item.kind,
          title: item.display_title,
          duration_minutes: item.duration_minutes,
          owner: item.owner&.display_name,
          owner_id: item.owner_id,
          state: item.state.to_s,
          # L'horloge du point courant (v1 `meeting-clock` sur la pilule de durée) :
          # depuis quand on y est ; null pour les autres points.
          current_since: (entry.current_agenda_item_since&.iso8601 if item.state.to_s == "current"),
          description_html: (item.rich_text_description.to_s if item.description?),
          note_html: (item.note.body.to_s if item.note?),
          # La note du point se réécrit dans l'éditeur par `PUT …/note` : ouverte à
          # quiconque écrit au projet (aucune garde de rôle, ISC-1064), jamais sur
          # une pause. Le HTML de travail, assaini, préremplit l'éditeur.
          can_note: holds && !item.pause?,
          note_source: (work(item.note&.body) if holds && !item.pause?),
          # Michael, 2026-12-16 — un point non traité reporté à la prochaine réunion.
          postponed_to: (postponed_to_label(item) if item.point? && !item.covered?),
          # Michael, 2026-12-17 : les slides du point, partagées pendant la réunion.
          slides: (AgendaSlideDeckResource.new(item.slide_deck).to_h if item.slide_deck)
        }
      end
    end

    def note(n, viewer)
      { id: n.id, author: n.user.display_name, mine: n.user_id == viewer&.id, html: n.body.to_s, updated_label: timestamp(n.updated_at) }
    end

    # MA note, à réécrire dans l'éditeur : son HTML de travail (le client
    # l'assainit avant de l'afficher), même vide.
    def my_note(entry, viewer)
      n = entry.meeting_notes.find_by(user_id: viewer.id)
      n && { id: n.id, html: work(n.body), updated_label: timestamp(n.updated_at) }
    end

    # Où ranger une tâche : les mêmes offres que la modale v1, bornées à ce
    # lecteur (la garde reste au modèle). `projects` pour l'ajout,
    # `lists` (« Projet · Liste ») pour ranger, `list_projects` pour y créer
    # une liste neuve.
    def targets(viewer, project)
      hub = project.hub
      activities, projects = MeetingAction.target_projects(viewer, hub).partition(&:academy?)
      {
        projects: projects.map { |p| { id: p.id, name: p.name } },
        # Chaque activité Academy en cours ou à venir a sa liste (Michael, 2027-01-01).
        activities: Academio::TaskCards.current(activities).map { |p| { id: p.id, name: p.name, from: p.academy_first_day&.iso8601 } },
        # Où va une tâche dont on ne choisit pas la liste (`ScheduleEntry#default_task_list!`) :
        # la liste de l'activité quand la réunion en est une séance, « à ranger » sinon.
        default_activity: (project.name if project.academy?),
        lists: MeetingAction.promotion_targets(viewer, hub).map { |label, id| { id: id, label: label } },
        list_projects: MeetingAction.promotion_projects(viewer, hub).map { |p| { id: p.id, name: p.name } },
        # Michael, 2026-12-17 : les listes des « Tâches du collectif », en tête de « Ranger ».
        collective_lists: MeetingAction.hub_task_lists(viewer, hub).map { |l, n| { id: l.id, title: l.title, open_count: n } },
        # Pour « + Nouvelle liste… » : le todoset de la section, à qui peut y écrire.
        collective_todoset_id: MeetingAction.hub_todoset_for(viewer, hub)&.id
      }
    end

    # Où vit la tâche née de l'action : nommée toujours, liée seulement si ce
    # lecteur peut ouvrir son projet.
    def action(a, viewer)
      todo = a.todo_recording
      workable = todo && todo.bucket.is_a?(Project) && Project.openable_by(viewer, todo.bucket.hub).exists?(id: todo.bucket_id)
      {
        id: a.id,
        body: a.body,
        assignees: a.assignees.map(&:display_name),
        assignee_ids: a.assignee_ids,
        added_by: a.created_by&.display_name,
        state: a.state.to_s,
        carried: a.carried_from_id.present?,
        detail: (task_detail(a, todo) if todo),
        todo: todo && { location: a.todo_location, list_id: todo.parent_id, url: (workable ? "/app/projects/#{todo.bucket_id}/todos/#{todo.id}" : (todo.bucket.is_a?(Library) && todo.bucket.writable_by?(viewer) ? "/app/tasks/todos/#{todo.id}" : nil)),
                       # « À ranger » : née sans liste choisie, ou déjà dans celle de son sujet.
                       to_file: a.to_file? },
        # ISC-1058 : un fait, pas un refus. L'assigné ne pourra pas ouvrir la tâche.
        no_access: (without_access(a, todo) if todo)
      }
    end

    def decision(d)
      { id: d.id, subject: d.subject, outcome: d.outcome, created_by: d.created_by&.display_name,
        created_at: d.created_at&.iso8601 }
    end

    # La modale de détail de la v1 (ISC-1056) : la description (notes de la
    # tâche, sans le paragraphe d'origine) et les sous-tâches vivantes.
    def task_detail(action, todo)
      {
        description_html: HELPERS.sanitize_action_text_content(ActionText::Content.new(action.todo_description_html)).to_s,
        subtasks: todo.children.where(recordable_type: "Todo").active.order(:position, :id).includes(:recordable).map do |s|
          { id: s.id, title: s.title, completed: s.recordable.completed? }
        end
      }
    end

    def without_access(action, todo)
      who = action.todo_assignee
      who && I18n.t("meeting_actions.assigne_sans_acces", who: who.display_name.split(" ").first, project: todo.bucket&.name)
    end

    def minutes_actions(recording, viewer)
      entry = recording.recordable
      {
        # Le HTML de travail, pour préremplir l'éditeur (le client l'assainit).
        source: entry.minutes? ? work(entry.minutes) : "",
        by_hand: entry.minutes_written_by_hand?,
        can_request: entry.minutes_requestable_by?(viewer),
        can_share: entry.actionable_by?(viewer) && entry.nova_minutes?,
        # Le lien public du compte rendu (v1 `public_links/_control`, 2026-11-27) :
        # offert dès qu'il y a un compte rendu à montrer, à qui écrit au projet
        # (le bloc entier l'exige déjà). null quand il n'y a rien à partager.
        public_link: (public_link(recording) if Public::RecordingsController.shareable?(recording))
      }
    end

    # `link` : null tant que personne n'a obtenu de lien ; sinon son état et son
    # chemin (le client y pose sa propre origine).
    def public_link(recording)
      link = recording.public_link
      { link: link && { active: link.active, path: Rails.application.routes.url_helpers.public_recording_path(link.token) } }
    end

    def planned_schedules(entry)
      format = "%Y-%m-%dT%H:%M"
      { started_at: entry.starts_at&.in_time_zone&.strftime(format), ended_at: (entry.ends_at || entry.starts_at)&.in_time_zone&.strftime(format) }
    end

    def minutes(recording, entry, written: false, with_link: false)
      {
        html: entry.minutes.to_s,
        public_link: (public_link(recording) if with_link && written && Public::RecordingsController.shareable?(recording)),
        by_nova: entry.nova_minutes?,
        retouched: entry.nova_minutes_retouched?,
        template: entry.nova_minutes_template.presence,
        edited_by: entry.minutes_edited_by&.display_name,
        # La signature datée de la v1 (`minutes/_stream`) : « le 4 septembre à
        # 17 h 32 · gabarit … » pour Nova, « Retouché par … le … à … » ou
        # « Écrit par … le … à … » pour la dernière main humaine.
        edited_at: entry.minutes_edited_at&.iso8601,
        nova_stamp: (HELPERS.minutes_stamp(entry) if entry.nova_minutes_at && (entry.nova_minutes? || entry.nova_minutes_retouched?)),
        edit_stamp: human_signature(entry)
      }
    end

    def human_signature(entry)
      return nil unless entry.minutes_edited_at

      if entry.nova_minutes_retouched? then HELPERS.minutes_edit_stamp(entry, "retouche")
      elsif !entry.nova_minutes? then HELPERS.minutes_edit_stamp(entry, "ecrit_par")
      end
    end

    # Le HTML de TRAVAIL d'un texte riche, pour préremplir un éditeur : le
    # contenu sans sa mise en page, passé au même assainisseur qu'ActionText
    # (balises et attributs permis, pièces jointes `action-text-attachment`
    # gardées pour l'aller-retour). Jamais le corps brut : il peut porter
    # `<script>`, un `onerror` ou un lien `javascript:` venu d'un autre client.
    def work(text)
      content = text&.body
      content ? HELPERS.sanitize_action_text_content(content).to_s : ""
    end

    def proposals(entry, viewer)
      organized = entry.organized_by?(viewer)
      target = (entry.postpone_target(viewer) if organized)
      supports = entry.proposable_by?(viewer)
      {
        items: entry.agenda_proposals.ordered.includes(:author, :postponed_from, :refused_by, :supporters).map do |p|
          {
            id: p.id,
            title: p.title,
            description: p.description,
            author: p.author&.display_name,
            mine: p.author_id == viewer&.id,
            # Michael, 2026-12-15 — le refus motivé (la proposition reste
            # visible, avec la note) et les soutiens (« 👍 »).
            refused: p.refused?,
            refused_by: p.refused_by&.display_name,
            refusal_note: p.refusal_note,
            supporters: p.supporters.map(&:display_name),
            supported: p.supporters.any? { |u| u.id == viewer&.id },
            can_support: supports && p.author_id != viewer&.id,
            postponed_from: (I18n.t("agenda_proposals.reporte_de", date: I18n.l(p.postponed_from.starts_at.to_date, format: :long)) if p.postponed_from&.starts_at)
          }
        end,
        can_propose: entry.proposable_by?(viewer),
        closed_notice: (if entry.cancelled? then I18n.t("agenda_proposals.annulee")
                        elsif entry.proposals_closed? then I18n.t("agenda_proposals.closes")
                        end),
        # Les gestes d'organisateur : ajouter à l'ordre du jour (pas sur une
        # réunion annulée), reporter, supprimer. La garde reste au modèle.
        can_decide: organized,
        can_accept: organized && entry.agenda_editable_by?(viewer),
        postpone_to: (target && I18n.t("agenda_proposals.report_vers", title: target.recording.title, date: I18n.l(target.starts_at.to_date, format: :long))),
        postpone_unavailable: (report_impossible(entry) if organized && target.nil?),
        title_max: AgendaProposal::TITLE_MAX,
        description_max: AgendaProposal::DESCRIPTION_MAX,
        refusal_note_max: AgendaProposal::REFUSAL_NOTE_MAX
      }
    end

    def report_impossible(entry)
      return I18n.t("agenda_proposals.report_sans_type") unless entry.meeting_type

      I18n.t("agenda_proposals.report_impossible", type: entry.meeting_type.name)
    end

    def last_time(entry, viewer, summaries)
      recap = MeetingRecap.for(entry: entry, viewer: viewer)
      return nil unless recap

      previous = recap.previous
      {
        previous: { id: recap.previous_recording.id, label: HELPERS.meeting_neighbor_label(previous, :next), url: "/app/meetings/#{recap.previous_recording.id}" },
        summary_paragraphs: recap.summary_paragraphs,
        minutes: recap.minutes?,
        total: recap.total,
        tallies_title: (I18n.t("meeting_recap.par_personne", at_time: I18n.l(previous.starts_at.to_date, format: "%B %Y")) if recap.total.positive?),
        tallies: recap.tallies.map { |t| summary(recap, t) },
        outstanding: recap.outstanding_actions.map { |a| { id: a.id, body: a.body, owner: a.owner&.display_name, carried: recap.carried?(a) } },
        # Les tâches encore ouvertes de TOUTES les éditions d'avant, à trier à
        # l'ouverture (`MeetingBacklog`). Une réunion terminée n'a plus rien à trier.
        open_tasks: entry.meeting_ended? ? [] : MeetingBacklog.for(entry: entry, viewer: viewer).tasks.map { |t| open_task(t) },
        can_carry: summaries
      }
    end

    def open_task(t)
      day = t.since.starts_at.to_date
      {
        id: t.action.id, body: t.action.body, kept: t.kept,
        owner_id: t.action.owner_id, assignees: t.action.assignees.map(&:display_name),
        since: { url: "/app/meetings/#{t.since.recording.id}", label: I18n.t("meeting_recap.notee_le", date: I18n.l(day, format: :long)) },
        age_label: (I18n.t("meeting_recap.il_y_a", duration: HELPERS.distance_of_time_in_words(day, Date.current)) if day < Date.current)
      }
    end

    def summary(recap, t)
      {
        owner_id: t.owner&.id,
        owner: t.owner&.display_name,
        total: t.total,
        settled: t.settled,
        outstanding: t.outstanding,
        percent: t.percent,
        count_label: I18n.t("meeting_recap.faites", count: t.settled, total: t.total),
        open_label: (I18n.t("meeting_recap.ouvertes", count: t.outstanding) unless t.complete?),
        # Le détail par personne (v1 : la modale D14), chaque action et son état en un mot.
        actions: t.owner ? recap.actions_for(t.owner).map { |a| { id: a.id, body: a.body, settled: a.settled?, state_label: I18n.t("meeting_recap.etats.#{a.state}") } } : []
      }
    end

    def transcript(entry, recording, viewer, project)
      tr = entry.meeting_transcript
      return { present: false } unless tr
      # Le détail technique d'un échec (sortie brute de ffmpeg / whisper) : aux
      # admins du hub seulement, comme à l'écran v1 (#1075).
      admin = viewer.memberships.find_by(hub_id: project&.hub_id)&.admin? ? true : false
      failed = tr.failed? || tr.unavailable?

      {
        present: true,
        status: tr.status,
        status_label: HELPERS.transcript_status_label(tr),
        ready: tr.ready?,
        audio_name: (tr.audio.filename.to_s if tr.audio.attached?),
        duration_label: HELPERS.transcript_duration(tr.duration_seconds),
        voices_total: tr.voices_total,
        voices_attributed: tr.voices_attributed,
        processing_since: (HELPERS.transcript_duration(tr.processing_elapsed_seconds) if tr.processing?),
        unavailable: tr.unavailable?,
        failure: (I18n.t(tr.failure_key) if tr.failed?),
        # Les adresses de l'écran React ; l'écoute et le fichier se servent par l'API.
        voices_url: "/app/meetings/#{recording.id}/voices",
        download_url: ("/api/v1/recordings/#{recording.id}/transcript/download" if tr.ready?),
        # Relancer : après un échec, ou le jour où la chaîne serveur arrive, et
        # seulement s'il y a un enregistrement à retranscrire.
        can_retry: (failed && tr.audio.attached? ? true : false),
        error_detail: (tr.error_detail.presence if admin && failed),
        # Déposer un nouveau transcript pendant une transcription est refusé :
        # l'écran le dit au lieu d'offrir le geste.
        busy: tr.busy?
      }
    end

    def date(t) = t && I18n.l(t.to_date, format: "%-d %B %Y")

    def timestamp(t) = I18n.l(t, format: "%-d %B %Y à %H:%M")
  end
end
