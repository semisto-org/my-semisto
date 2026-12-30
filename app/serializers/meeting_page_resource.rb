# v2 : la page d'une réunion en lecture (`GET /api/v1/my/meetings/:id`). Même
# lecture que l'écran v1 `schedule_entries#show` ; hors mode réunion, comme à
# l'écran, ni ordre du jour, ni statut, ni compte rendu. Le texte riche sort par
# `RichText#to_s` : le rendu ActionText, ASSAINI, pour tout client (jeton compris).
class MeetingPageResource
  HELPERS = ApplicationController.helpers
  URLS = Rails.application.routes.url_helpers
  GOOGLE_LIBELLES = { "synced" => "google_calendar.etat_synchronise", "pending" => "google_calendar.etat_en_attente", "failed" => "google_calendar.etat_echec" }.freeze

  class << self
    # `paragraphs` : le texte découpé sur ses lignes vides, prêt à rendre en
    # `<p>`. `by_hand` : une personne l'a corrigé (et la routine n'y touche plus).
    def resume(entry)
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
      reunion = entry.meeting_mode?
      ecrit = project&.writable_by?(viewer) ? true : false
      organise = reunion && ecrit && entry.actionable_by?(viewer) ? true : false
      # Notes et tâches : ouvertes à quiconque ÉCRIT au projet (D2, #1204), sauf
      # sur un événement annulé où l'éditeur et l'ajout disparaissent (ISC-1041).
      tient = ecrit && !entry.cancelled?
      {
        id: recording.id,
        title: recording.title,
        url_v1: "/schedule_entries/#{recording.id}",
        project: project && { id: project.id, name: project.name, url: "/app/projects/#{project.id}" },
        when_label: HELPERS.schedule_entry_when(entry).presence,
        # Brussels calendar day of the start (ISO 8601); the v2 Page fact hides
        # for events on or after 2026-11-01 (legacy document page kept before).
        starts_at: entry.starts_at&.iso8601,
        location: lieu(entry),
        # #381 : le lieu de formation du projet (activité Academy), quand il a des
        # coordonnées. Le seul endroit d'où la carte du panneau Agenda tire un point :
        # aucun géocodage. Toujours du hub du projet (isolation stricte).
        training_location: lieu_de_formation(project),
        video_url: (entry.meeting_url if entry.joinable?),
        # « Obtenir un lien Google Meet » (v1 `_details`, ISC-821) : offert à
        # quiconque voit l'événement (`can_create_meeting_link?`), tant qu'il n'a
        # pas de lien, n'est ni annulé ni terminé. Jamais automatique : c'est un
        # bouton. `available` dit si Google est branché (sinon le bouton se
        # montre éteint, avec la raison).
        meeting_link_offer: offre_visio(entry, viewer),
        # « N en ligne » à côté de « Rejoindre » (v1 `_meet_presence`) : vrai
        # seulement pendant le créneau d'une réunion qui a un lien Google Meet,
        # Google branché. Le nombre se lit à part
        # (`GET /my/meetings/:id/meet_presence`), relu toutes les 30 s.
        meet_presence: entry.joinable? && GoogleMeet::Config.available? && entry.meet_presence_window?,
        notes_html: (entry.notes.to_s if entry.notes.present? && entry.notes.to_plain_text.strip.present?),
        cancelled: entry.cancelled? ? { reason: entry.cancellation_reason.presence, by: entry.cancelled_by&.display_name } : nil,
        meeting_mode: reunion,
        # Les gestes d'organisateur (démarrer, terminer, tenir l'ordre du jour) :
        # la garde du modèle (`organized_by?`) ET le droit d'écrire au projet.
        can_organize: organise,
        can_write: tient,
        # « Cette réunion a eu lieu » (v1 `meeting_held`) : le rattrapage d'un
        # événement passé que personne n'a démarré, aux organisateurs, sur un
        # événement non annulé. `held_defaults` préremplit le début et la fin
        # réels (les horaires prévus, en heure locale `AAAA-MM-JJThh:mm`).
        can_record_past_meeting: (organise && !entry.cancelled? && entry.can_record_past_meeting? ? true : false),
        held_defaults: (horaires_prevus(entry) if organise && !entry.cancelled? && entry.can_record_past_meeting?),
        # « Cette réunion n'a pas eu lieu » : aux organisateurs et aux admins du
        # hub, sur une réunion démarrée ou terminée, non annulée.
        can_reset_meeting: (reunion && !entry.cancelled? && entry.can_reset_meeting? && entry.meeting_resettable_by?(viewer) ? true : false),
        # « Reprendre la réunion » : même public, sur une réunion terminée.
        can_resume_meeting: (reunion && !entry.cancelled? && entry.can_resume_meeting? && entry.meeting_resettable_by?(viewer) ? true : false),
        status: (statut(entry) if reunion),
        # L'horloge de la réunion (v1 `meeting-clock`, bandeau « En réunion
        # depuis … ») : l'instant du démarrage, la durée prévue de l'événement
        # (le seuil orange à cinq minutes, rouge au-delà). Sans heure de fin,
        # pas de seuil.
        started_at: (entry.meeting_started_at&.iso8601 if reunion && entry.meeting_running?),
        planned_minutes: (entry.event_duration_minutes if reunion && entry.meeting_running?),
        type: entry.meeting_type&.then { |t| { id: t.id, name: t.name, url: "/app/meetings/types/#{t.id}" } },
        previous: (voisine(entry.previous_meeting(viewer)) if reunion),
        next: (voisine(entry.next_meeting(viewer)) if reunion),
        organizers: entry.organizers.map(&:display_name),
        participants: entry.participants.map(&:display_name),
        participant_ids: entry.participants.map(&:id),
        attendees: entry.attended_users.map(&:display_name),
        agenda: reunion ? ordre_du_jour(entry, tient) : [],
        # « Planifier la prochaine » (v1 `next_editions#new`) : offert à qui écrit
        # au projet sur une réunion TERMINÉE d'un type, non annulée. Le composer
        # (`/app/events/new?next_from=`) se préremplit de cette édition, date vide.
        next_edition: (prochaine_edition(recording, entry, viewer) if tient),
        # Porteur d'un point : organisateurs et participants de CETTE réunion
        # (pas tout le projet ni l'annuaire du hub).
        owner_options: organise ? porteurs_du_point(entry) : [],
        # Les personnes à qui confier une tâche : les humains du hub (`assign!`).
        people: tient ? entry.designatable_people.map { |u| { id: u.id, name: u.display_name } } : [],
        meeting_notes: entry.meeting_notes.includes(:user, :rich_text_body).select(&:content?).map { |n| note(n, viewer) },
        my_note: (ma_note(entry, viewer) if tient),
        actions: entry.meeting_actions.includes(:owner, :created_by, todo_recording: %i[recordable bucket parent]).map { |a| action(a, viewer) },
        # Les décisions consignées en séance (Michael, 2026-12-17), de l'événement.
        decisions: entry.meeting_decisions.includes(:created_by).map { |d| decision(d) },
        task_targets: (cibles(viewer, project.hub) if tient),
        # Le compte rendu se lit dès qu'il existe, réunion à venir, en cours ou
        # terminée, comme en v1 (`show` l.339/412 : `_details`, `skip_minutes:
        # meeting_ended?`). Le lien public l'accompagne pour qui écrit au projet,
        # sauf sur une réunion TERMINÉE, dont la section du compte rendu
        # (`minutes_gestures`) le porte.
        minutes: (compte_rendu(recording, entry, ecrit: ecrit, avec_lien: !(reunion && entry.meeting_ended?)) if entry.minutes?),
        # Le RÉSUMÉ du compte rendu (~150 mots, Michael 2026-12-16) : en tête de
        # la page et dans le panneau de l'Agenda. Écrit par la routine
        # quotidienne ou par Nova, corrigeable par qui écrit au projet.
        recap_summary: (resume(entry) if reunion && entry.minutes? && entry.recap_summary?),
        can_edit_summary: (reunion && ecrit && entry.minutes? ? true : false),
        # Les gestes du compte rendu, une fois la réunion terminée (v1
        # `minutes/_section`) : l'écrire ou le retoucher (quiconque écrit au
        # projet), le demander à Nova (`minutes_requestable_by?`), re-prévenir les
        # participants (organisateurs, sur un compte rendu de Nova). Les gardes
        # restent au modèle ; ceci n'est que l'affordance.
        minutes_gestures: (gestes_compte_rendu(recording, viewer) if reunion && ecrit && entry.meeting_ended?),
        # « Regénérer le résumé » (v1 `_menu`) : une surface de réunion, pour les
        # organisateurs, quand un compte rendu existe (la garde est celle de
        # `POST /recordings/:id/recap_summary`).
        can_regenerate_summary: (reunion && entry.minutes? && entry.actionable_by?(viewer) ? true : false),
        # La ligne sous le titre (v1 `show`) : « Ajouté par », masqué pendant la
        # réunion, la récurrence, et l'heure de fin d'une réunion terminée.
        # `created_at` : date et heure de création de l'événement (pied de page v2).
        creator: (recording.creator&.display_name unless entry.meeting_running?),
        created_at: recording.created_at&.iso8601,
        recurrence_label: (entry.recurrence_label if entry.recurring?),
        ended_times: (HELPERS.meeting_ended_times(entry) if reunion && entry.meeting_ended?),
        # Les liens utiles du type, lus en mode réunion seulement (ISC-1257).
        type_links: reunion && entry.meeting_type ? entry.meeting_type.links.map { |l| Api::V1::MeetingTypeLinksController.serialize(l) } : [],
        # « La dernière fois » : le même calcul que l'écran (`MeetingRecap`),
        # borné à ce que CE lecteur voit. La reprise s'offre à qui écrit au projet.
        last_time: derniere_fois(entry, viewer, tient),
        # Le transcript en lecture (v1 `transcripts/_stream`) : son état, ses
        # voix ; les répliques se lisent par `GET /recordings/:id/transcript`.
        transcript: (transcript(entry, recording, viewer, project) if reunion && !entry.cancelled? && (entry.meeting_ended? || entry.meeting_transcript)),
        # Les séparateurs « Pendant / Après la réunion » du fil se dérivent des
        # horodatages, comme en v1.
        thread_separators: HELPERS.meeting_thread_separators(entry).map { |sep| { label: sep[:label], at: sep[:at].iso8601(3) } },
        # Les propositions de points (v1 `agenda_proposals/_section`), en mode
        # réunion : rendues s'il y en a ou si ce lecteur peut proposer.
        proposals: (propositions(entry, viewer) if reunion),
        # La fiche d'un ÉVÉNEMENT (v1 `_details` et `_menu`, hors mode réunion
        # comme en réunion) : le fichier .ics, l'état de la synchro Google, la
        # page de l'événement (l'ouvrir, ou la créer pour qui écrit au projet) et
        # les inscriptions publiques, à qui écrit au projet seulement (#226).
        event: evenement(recording, entry, ecrit, viewer),
        # « Remplir les timesheets » / « Corriger les heures » (v1
        # `group_timesheets`, #1140, ISC-1449) : aux organisateurs, une fois la
        # réunion derrière nous. La modale se prégarnit de ce bloc ; l'envoi
        # passe par `POST` (premier pointage) ou `PATCH` (correction) sur
        # `/recordings/:id/timesheets`.
        group_timesheet: (feuilles_du_groupe(recording, entry, viewer) if ecrit),
        # « Heures pointées » (v1 `timesheets/_section` et, après la réunion,
        # `_participants_stream`, ISC-1457→1459) : en LECTURE, pour tout lecteur
        # de la fiche, comme à l'écran.
        timesheets: heures_pointees(entry, viewer)
        # Le fil hérité de la spine (v1 `shared/comment_thread`), ouvert même sur
        # une réunion annulée (c'est là qu'on discute du report), fermé à qui ne
        # fait que lire le projet et sur un fil clos ; les boosts et les abonnés.
      }.merge(RecordingThreadFields.call(recording, viewer: viewer, writable: ecrit))
    end

    private

    def evenement(recording, entry, ecrit, viewer)
      page = entry.page&.recording
      google = entry.google_sync_state
      {
        ics_url: URLS.ical_schedule_entry_path(recording),
        google_sync: (google == "off" ? nil : { state: google, label: I18n.t(GOOGLE_LIBELLES.fetch(google)), url: entry.google_sync_url }),
        # « Page : <titre> » et l'extrait de 140 caractères de la v1 `_details`.
        page: page && { id: page.id, title: page.title, url: "/app/projects/#{page.bucket_id}/documents/document/#{page.id}", excerpt: extrait(page) },
        can_create_page: ecrit && page.nil?,
        registrations: (inscriptions(recording, entry) if ecrit),
        logistics: logistique(entry, recording.bucket),
        # « Annuler l'événement… » / « Rétablir l'événement » (v1
        # `_cancel_gesture`) : les droits de Modifier, rien sur un parent de
        # série ; l'affordance suit la garde du modèle (ni en cours, ni terminé).
        can_cancel: ecrit && !entry.cancelled? && !entry.series? && !entry.meeting_running? && !entry.meeting_ended?,
        can_reinstate: ecrit && entry.cancelled?,
        # « Renvoyer vers Google Agenda » (v1 `_menu`) : la bascule du hub
        # allumée, aux organisateurs seulement.
        can_resync_google: ecrit && GoogleCalendarSync.enabled?(entry.google_sync_hub) && entry.actionable_by?(viewer),
        # « Activer / Désactiver le mode réunion » (v1 `_menu`, ISC-1255) : aux
        # organisateurs, jamais pendant la réunion. `meeting_data` dit s'il y a
        # de la matière à masquer (ordre du jour, transcript, compte rendu) :
        # la confirmation ne se pose que dans ce cas, dans le sens « désactiver ».
        can_toggle_meeting_mode: ecrit && !entry.meeting_running? && entry.actionable_by?(viewer),
        meeting_data: entry.meeting_data?,
        # « Supprimer » (··· Organisation) : organisateurs désignés (ou le
        # repli `organized_by?`) et créateur·ice, plus le droit d'écrire au
        # projet. Pas à tout qui écrit seulement. Sur une série ou une
        # occurrence, la portée se choisit (`in_series`).
        can_delete: ecrit && (entry.organized_by?(viewer) || recording.creator_id == viewer.id),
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
        can_archive: ecrit,
        spotlighted: recording.spotlighted?,
        can_spotlight: !recording.spotlighted? && recording.spotlightable_by?(viewer),
        can_unspotlight: recording.spotlighted? && recording.spotlight_manageable_by?(viewer),
        notified: recording.notified_users.map(&:display_name)
      }
    end

    # Le bloc de la modale « Pointer les heures » : les mêmes défauts que la v1
    # (`GroupTimesheetsController#new` et `#pregarnir_depuis_les_lignes`), pour
    # que l'écran React n'invente aucune règle.
    def feuilles_du_groupe(recording, entry, viewer)
      return nil unless entry.group_timesheets_available?

      # :group (organisateurs, admins du hub) ou :self (un participant, sa
      # ligne seule) : la même modale, bornée à la personne en :self.
      portee = entry.group_timesheet_scope_for(viewer) or return nil
      projet = recording.bucket
      lignes = entry.group_timesheets_logged.to_a.uniq(&:user_id)
      lignes = lignes.select { |l| l.user_id == viewer.id } if portee == :self
      par_personne = lignes.index_by(&:user_id)
      correction = lignes.any?
      heures = lignes.map(&:hours).uniq
      notes = lignes.map { |l| l.description.to_s }.uniq
      defauts = entry.group_timesheet_default_ids.to_set
      personnes = portee == :self ? [ viewer ] : entry.group_timesheet_people
      {
        scope: portee.to_s,
        project_name: projet.name,
        tracking_enabled: projet.time_tracking_enabled?,
        can_open_settings: projet.hub.memberships.exists?(user_id: viewer.id, role: "admin"),
        day_label: I18n.l(entry.group_timesheet_day, format: :long_with_weekday),
        correction: correction,
        hours: (correction ? (heures.one? ? heures.first.to_f : nil) : entry.group_timesheet_hours),
        note: (correction && notes.one? ? notes.first : entry.group_timesheet_default_note),
        note_max: Timesheet::NOTE_MAX,
        people: personnes.map do |u|
          ligne = par_personne[u.id]
          {
            id: u.id,
            name: u.display_name,
            logged: ligne.present?,
            checked: portee == :self || (correction ? ligne.present? : defauts.include?(u.id)),
            kilometers: ligne ? ligne.kilometers.to_i : 0,
            billable: ligne ? ligne.billable? : true,
            beyond_package: ligne ? ligne.beyond_package? : false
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
    def heures_pointees(entry, viewer)
      apres = entry.meeting_ended?
      rattachees = entry.timesheets_rattaches.to_a
      presumees = entry.timesheets_presumes.to_a
      visible = apres ? presumees.any? : (rattachees.any? || presumees.any? || entry.meeting_past?)
      return nil unless visible || apres

      {
        section: visible,
        linked_in_participants: apres,
        linked: (apres ? [] : rattachees.map { |t| ligne_d_heures(t, viewer, entry) }),
        presumed: presumees.map { |t| ligne_d_heures(t, viewer, entry) },
        count: rattachees.size,
        hours_label: HELPERS.hours_label(rattachees.sum(&:hours)),
        total_label: (I18n.t("event_timesheets.compte", count: rattachees.size, hours: HELPERS.hours_label(rattachees.sum(&:hours))) if rattachees.any?),
        presumed_hint: (I18n.t("event_timesheets.presumees_aide", count: presumees.size) if presumees.any?),
        delete_hint: I18n.t("event_timesheets.suppression_aide"),
        people: (apres ? personnes_et_heures(entry, rattachees, viewer) : [])
      }
    end

    # La ligne de chaque personne après la réunion (v1 `_participants_stream`) :
    # invités, puis ceux « aussi là » (vus pendant, ou qui ont pointé sans être
    # de la liste).
    def personnes_et_heures(entry, rattachees, viewer)
      par_personne = rattachees.group_by(&:user_id)
      orga_ids = entry.organizers.map(&:id)
      invites = (entry.organizers.to_a + entry.participants.to_a).uniq
      vus = entry.attended_users.pluck(:id)
      aussi_la = User.where(id: (vus + par_personne.keys).uniq - invites.map(&:id)).par_nom.to_a
      (invites.map { |u| [ u, true ] } + aussi_la.map { |u| [ u, false ] }).map do |u, invite|
        {
          user_id: u.id,
          name: u.display_name,
          invited: invite,
          organizer: orga_ids.include?(u.id),
          attended: vus.include?(u.id),
          timesheets: (par_personne[u.id] || []).map { |t| ligne_d_heures(t, viewer, entry) }
        }
      end
    end

    def ligne_d_heures(sheet, viewer, entry)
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

    def extrait(page)
      texte = page.recordable.try(:body)&.to_plain_text.to_s.strip
      texte.presence && texte.truncate(140)
    end

    # La logistique d'une activité Academy (v1 `_details`), ailleurs rien.
    def logistique(entry, project)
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
    def inscriptions(recording, entry)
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

    def statut(entry)
      return "running" if entry.meeting_running?
      return "ended" if entry.meeting_ended?

      "upcoming"
    end

    def offre_visio(entry, viewer)
      return nil unless entry.can_create_meeting_link?(viewer)
      return nil if entry.cancelled? || entry.meeting_ended? || entry.meeting_url.present?

      { available: GoogleMeet::Config.available? }
    end

    # Le lieu de formation rattaché au projet (`projects.training_location_id`), s'il
    # est du MÊME hub que le projet et porte une latitude et une longitude. Ce que
    # l'écran des infos pratiques montre déjà aux participants (nom, adresse), plus
    # le point ; null sinon, jamais un bloc vide.
    def lieu_de_formation(project)
      place = project&.training_location
      return nil unless place && place.hub_id == project.hub_id && place.coordinates?

      { name: place.name, address: place.address.presence, latitude: place.latitude.to_f, longitude: place.longitude.to_f }
    end

    # Le lien visio est dérivé du lieu : il n'apparaît pas deux fois (v1 `_details`).
    def lieu(entry)
      place = entry.location.to_s
      join = entry.meeting_url
      place = place.sub(join, "").sub(/[\s·,;:|–-]+\z/, "") if join
      place.strip.presence
    end

    def voisine(autre)
      rec = autre&.recording
      return nil unless rec

      { id: rec.id, title: rec.title, date_label: date(autre.starts_at), url: "/app/meetings/#{rec.id}" }
    end

    # Comme la v1 (`show.html.erb`, ISC-1450) : réservé au mode réunion ; si la
    # prochaine édition (visible de ce lecteur, après celle-ci) existe, on la
    # nomme (`known`) au lieu de proposer d'en planifier une autre.
    def prochaine_edition(recording, entry, viewer)
      return nil unless entry.meeting_mode? && entry.meeting_type && entry.meeting_ended? && !entry.cancelled?

      suivante = entry.next_meeting(viewer)
      connue = suivante if suivante&.starts_at && entry.starts_at && suivante.starts_at > entry.starts_at
      {
        hub_id: recording.bucket.hub_id,
        project_id: recording.bucket_id,
        hint: I18n.t("meeting_next.hint", type: entry.meeting_type.name),
        known: (connue&.recording && { date_label: I18n.l(connue.starts_at.to_date, format: :long_with_weekday), url: "/app/meetings/#{connue.recording.id}" })
      }
    end

    # Organizers and participants of this meeting (uniq by id), for the point-owner picker.
    def porteurs_du_point(entry)
      (entry.organizers.to_a + entry.participants.to_a).uniq(&:id).sort_by(&:display_name).map { |u| { id: u.id, name: u.display_name } }
    end

    def postponed_to_label(item)
      cible = item.postponed_proposal&.schedule_entry
      return nil unless cible&.starts_at

      { date: I18n.l(cible.starts_at.to_date, format: :long), url: cible.recording && "/app/meetings/#{cible.recording.id}" }
    end

    def ordre_du_jour(entry, tient)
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
          can_note: tient && !item.pause?,
          note_source: (travail(item.note&.body) if tient && !item.pause?),
          # Michael, 2026-12-16 — un point non traité reporté à la prochaine réunion.
          postponed_to: (postponed_to_label(item) if item.point? && !item.covered?),
          # Michael, 2026-12-17 : les slides du point, partagées pendant la réunion.
          slides: (AgendaSlideDeckResource.new(item.slide_deck).to_h if item.slide_deck)
        }
      end
    end

    def note(n, viewer)
      { id: n.id, author: n.user.display_name, mine: n.user_id == viewer&.id, html: n.body.to_s, updated_label: horodatage(n.updated_at) }
    end

    # MA note, à réécrire dans l'éditeur : son HTML de travail (le client
    # l'assainit avant de l'afficher), même vide.
    def ma_note(entry, viewer)
      n = entry.meeting_notes.find_by(user_id: viewer.id)
      n && { id: n.id, html: travail(n.body), updated_label: horodatage(n.updated_at) }
    end

    # Où ranger une tâche : les mêmes offres que la modale v1, bornées à ce
    # lecteur (la garde reste au modèle). `projects` pour l'ajout,
    # `lists` (« Projet · Liste ») pour ranger, `list_projects` pour y créer
    # une liste neuve.
    def cibles(viewer, hub)
      {
        projects: MeetingAction.target_projects(viewer, hub).map { |p| { id: p.id, name: p.name } },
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
      ouvrable = todo && todo.bucket.is_a?(Project) && Project.openable_by(viewer, todo.bucket.hub).exists?(id: todo.bucket_id)
      {
        id: a.id,
        body: a.body,
        assignees: a.assignees.map(&:display_name),
        assignee_ids: a.assignee_ids,
        added_by: a.created_by&.display_name,
        state: a.state.to_s,
        carried: a.carried_from_id.present?,
        detail: (detail_tache(a, todo) if todo),
        todo: todo && { location: a.todo_location, list_id: todo.parent_id, url: (ouvrable ? "/app/projects/#{todo.bucket_id}/todos/#{todo.id}" : (todo.bucket.is_a?(Library) && todo.bucket.writable_by?(viewer) ? "/app/tasks/todos/#{todo.id}" : nil)),
                       # Still in the list born with the meeting (« à ranger ») or filed elsewhere.
                       in_meeting_list: liste_de_la_reunion?(todo, a) },
        # ISC-1058 : un fait, pas un refus. L'assigné ne pourra pas ouvrir la tâche.
        no_access: (sans_acces(a, todo) if todo)
      }
    end

    def decision(d)
      { id: d.id, subject: d.subject, outcome: d.outcome, created_by: d.created_by&.display_name,
        created_at: d.created_at&.iso8601 }
    end

    def liste_de_la_reunion?(todo, a)
      liste = todo.parent&.recordable
      liste.is_a?(Todolist) && liste.schedule_entry_id == a.schedule_entry_id
    end

    # La modale de détail de la v1 (ISC-1056) : la description (notes de la
    # tâche, sans le paragraphe d'origine) et les sous-tâches vivantes.
    def detail_tache(action, todo)
      {
        description_html: HELPERS.sanitize_action_text_content(ActionText::Content.new(action.todo_description_html)).to_s,
        subtasks: todo.children.where(recordable_type: "Todo").active.order(:position, :id).includes(:recordable).map do |s|
          { id: s.id, title: s.title, completed: s.recordable.completed? }
        end
      }
    end

    def sans_acces(action, todo)
      qui = action.todo_assignee
      qui && I18n.t("meeting_actions.assigne_sans_acces", who: qui.display_name.split(" ").first, project: todo.bucket&.name)
    end

    def gestes_compte_rendu(recording, viewer)
      entry = recording.recordable
      {
        # Le HTML de travail, pour préremplir l'éditeur (le client l'assainit).
        source: entry.minutes? ? travail(entry.minutes) : "",
        by_hand: entry.minutes_written_by_hand?,
        can_request: entry.minutes_requestable_by?(viewer),
        can_share: entry.actionable_by?(viewer) && entry.nova_minutes?,
        # Le lien public du compte rendu (v1 `public_links/_control`, 2026-11-27) :
        # offert dès qu'il y a un compte rendu à montrer, à qui écrit au projet
        # (le bloc entier l'exige déjà). null quand il n'y a rien à partager.
        public_link: (lien_public(recording) if Public::RecordingsController.shareable?(recording))
      }
    end

    # `link` : null tant que personne n'a obtenu de lien ; sinon son état et son
    # chemin (le client y pose sa propre origine).
    def lien_public(recording)
      link = recording.public_link
      { link: link && { active: link.active, path: Rails.application.routes.url_helpers.public_recording_path(link.token) } }
    end

    def horaires_prevus(entry)
      format = "%Y-%m-%dT%H:%M"
      { started_at: entry.starts_at&.in_time_zone&.strftime(format), ended_at: (entry.ends_at || entry.starts_at)&.in_time_zone&.strftime(format) }
    end

    def compte_rendu(recording, entry, ecrit: false, avec_lien: false)
      {
        html: entry.minutes.to_s,
        public_link: (lien_public(recording) if avec_lien && ecrit && Public::RecordingsController.shareable?(recording)),
        by_nova: entry.nova_minutes?,
        retouched: entry.nova_minutes_retouched?,
        template: entry.nova_minutes_template.presence,
        edited_by: entry.minutes_edited_by&.display_name,
        # La signature datée de la v1 (`minutes/_stream`) : « le 4 septembre à
        # 17 h 32 · gabarit … » pour Nova, « Retouché par … le … à … » ou
        # « Écrit par … le … à … » pour la dernière main humaine.
        edited_at: entry.minutes_edited_at&.iso8601,
        nova_stamp: (HELPERS.minutes_stamp(entry) if entry.nova_minutes_at && (entry.nova_minutes? || entry.nova_minutes_retouched?)),
        edit_stamp: signature_humaine(entry)
      }
    end

    def signature_humaine(entry)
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
    def travail(texte)
      contenu = texte&.body
      contenu ? HELPERS.sanitize_action_text_content(contenu).to_s : ""
    end

    def propositions(entry, viewer)
      organise = entry.organized_by?(viewer)
      cible = (entry.postpone_target(viewer) if organise)
      soutient = entry.proposable_by?(viewer)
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
            can_support: soutient && p.author_id != viewer&.id,
            postponed_from: (I18n.t("agenda_proposals.reporte_de", date: I18n.l(p.postponed_from.starts_at.to_date, format: :long)) if p.postponed_from&.starts_at)
          }
        end,
        can_propose: entry.proposable_by?(viewer),
        closed_notice: (if entry.cancelled? then I18n.t("agenda_proposals.annulee")
                        elsif entry.proposals_closed? then I18n.t("agenda_proposals.closes")
                        end),
        # Les gestes d'organisateur : ajouter à l'ordre du jour (pas sur une
        # réunion annulée), reporter, supprimer. La garde reste au modèle.
        can_decide: organise,
        can_accept: organise && entry.agenda_editable_by?(viewer),
        postpone_to: (cible && I18n.t("agenda_proposals.report_vers", title: cible.recording.title, date: I18n.l(cible.starts_at.to_date, format: :long))),
        postpone_unavailable: (report_impossible(entry) if organise && cible.nil?),
        title_max: AgendaProposal::TITLE_MAX,
        description_max: AgendaProposal::DESCRIPTION_MAX,
        refusal_note_max: AgendaProposal::REFUSAL_NOTE_MAX
      }
    end

    def report_impossible(entry)
      return I18n.t("agenda_proposals.report_sans_type") unless entry.meeting_type

      I18n.t("agenda_proposals.report_impossible", type: entry.meeting_type.name)
    end

    def derniere_fois(entry, viewer, reprend)
      recap = MeetingRecap.for(entry: entry, viewer: viewer)
      return nil unless recap

      precedente = recap.previous
      {
        previous: { id: recap.previous_recording.id, label: HELPERS.meeting_neighbor_label(precedente, :next), url: "/app/meetings/#{recap.previous_recording.id}" },
        summary_paragraphs: recap.summary_paragraphs,
        minutes: recap.minutes?,
        total: recap.total,
        tallies_title: (I18n.t("meeting_recap.par_personne", quand: I18n.l(precedente.starts_at.to_date, format: "%B %Y")) if recap.total.positive?),
        tallies: recap.tallies.map { |t| bilan(recap, t) },
        outstanding: recap.outstanding_actions.map { |a| { id: a.id, body: a.body, owner: a.owner&.display_name, carried: recap.carried?(a) } },
        # Les tâches encore ouvertes de TOUTES les éditions d'avant, à trier à
        # l'ouverture (`MeetingBacklog`). Une réunion terminée n'a plus rien à trier.
        open_tasks: entry.meeting_ended? ? [] : MeetingBacklog.for(entry: entry, viewer: viewer).tasks.map { |t| tache_ouverte(t) },
        can_carry: reprend
      }
    end

    def tache_ouverte(t)
      jour = t.since.starts_at.to_date
      {
        id: t.action.id, body: t.action.body, kept: t.kept,
        owner_id: t.action.owner_id, assignees: t.action.assignees.map(&:display_name),
        since: { url: "/app/meetings/#{t.since.recording.id}", label: I18n.t("meeting_recap.notee_le", date: I18n.l(jour, format: :long)) },
        age_label: (I18n.t("meeting_recap.il_y_a", duree: HELPERS.distance_of_time_in_words(jour, Date.current)) if jour < Date.current)
      }
    end

    def bilan(recap, t)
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
      echoue = tr.failed? || tr.unavailable?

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
        can_retry: (echoue && tr.audio.attached? ? true : false),
        error_detail: (tr.error_detail.presence if admin && echoue),
        # Déposer un nouveau transcript pendant une transcription est refusé :
        # l'écran le dit au lieu d'offrir le geste.
        busy: tr.busy?
      }
    end

    def date(t) = t && I18n.l(t.to_date, format: "%-d %B %Y")

    def horodatage(t) = I18n.l(t, format: "%-d %B %Y à %H:%M")
  end
end
