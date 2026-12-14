module Api
  module V1
    # Parité interface ↔ API (domaine « reunions ») — le COMPOSER RICHE d'un
    # événement par jeton : créer sous un calendrier, éditer et supprimer en
    # honorant la PORTÉE RÉCURRENTE (ISC-171 : `this` / `following` / `all`).
    #
    # `POST/PATCH /recordings` savent déjà composer un événement nu et en
    # retoucher quelques champs ; ce qui manquait, c'est le geste ENTIER de
    # l'écran — participants, organisateurs, récurrence, logistique, type de
    # réunion, déménagement vers un autre projet, et surtout la portée sur une
    # série. Rien n'est réécrit ici : le contrôleur inclut le MÊME concern que
    # `ScheduleEntriesController` et `CalendarController`
    # (`ScheduleEntryComposition`), et appelle les mêmes méthodes
    # (`create_schedule_entry!`, `update_schedule_entry!`,
    # `destroy_schedule_entry!`, `requested_target_project`).
    #
    # Le corps porte les champs sous `schedule_entry` (les mêmes clés que le
    # formulaire : title, starts_at, ends_at, all_day, location, notes,
    # minutes, meeting_mode, meeting_type_id, recurrence,
    # recurrence_until, interval, monthday, weekdays[], participant_ids[],
    # organizer_ids[], facilitator_ids[], meeting_point, accommodation_info,
    # meals_info, packing_list). `recurring_scope` et `target_project_id` sont à
    # la racine, comme à l'écran.
    #
    # Les refus du modèle sont TRADUITS, jamais réécrits : 403
    # `organizers_only` (bascule du mode réunion hors organisateurs), 422
    # `meeting_running`, 422 `not_a_meeting`, 422 `meeting_state`.
    class ScheduleEntriesController < BaseController
      include ScheduleEntryComposition

      before_action { require_scope!(:projecto) }

      rescue_from ScheduleEntry::NotOrganizerError, with: :organizers_only
      rescue_from ScheduleEntry::MeetingRunning, with: :meeting_running
      rescue_from ScheduleEntry::NotAMeeting, with: :not_a_meeting
      rescue_from ScheduleEntry::MeetingStateError, with: :meeting_state

      # POST /recordings/{recording_id}/schedule_entries — `recording_id` est le
      # recording du CALENDRIER (Schedule) qui accueille l'événement.
      def create
        schedule = visible_recordings.where(recordable_type: "Schedule").find(params[:recording_id])
        params.require(:schedule_entry)
        recording = create_schedule_entry!(schedule)
        render json: RecordingResource.new(recording.reload).serialize, status: :created
      end

      # PATCH /recordings/{id}/schedule_entry — PARTIEL : seuls les champs
      # présents dans `schedule_entry` changent (un client envoie souvent un seul
      # champ). La méthode partagée garde la sémantique de FORMULAIRE de l'écran
      # (starts_at, ends_at, all_day, location toujours réécrits) : on
      # lui rend donc un formulaire COMPLET, en complétant les champs absents par
      # les valeurs actuelles — aucune règle d'écriture n'est dupliquée.
      def update
        params.require(:schedule_entry)
        # Résolu AVANT toute écriture : un projet cible refusé (404) ne doit pas
        # laisser derrière lui des horaires enregistrés à moitié.
        cible = requested_target_project(entry_recording)
        scope = recurring_scope
        completer_les_champs_absents!(entry_recording.recordable, scope)
        update_schedule_entry!(entry_recording, entry_recording.recordable, scope: scope, cible: cible)
        render json: RecordingResource.new(entry_recording.reload).serialize
      end

      # DELETE /recordings/{id}/schedule_entry?recurring_scope=… — à la
      # corbeille (jamais une destruction), selon la portée.
      def destroy
        destroy_schedule_entry!(entry_recording, entry_recording.recordable, scope: recurring_scope)
        head :no_content
      end

      private

      def entry_recording
        @entry_recording ||= visible_recordings.where(recordable_type: "ScheduleEntry").find(params[:id])
      end

      # Les champs que `apply_attributes` réécrit TOUJOURS. Les autres n'y sont
      # touchés que si leur clé est présente : rien à compléter pour eux.
      CHAMPS_DE_FORMULAIRE = %i[starts_at ends_at all_day location].freeze

      # La valeur actuelle de chaque champ absent, lue sur l'entrée que la
      # portée va réécrire : la SÉRIE pour following/all (ses horaires ne sont
      # pas ceux de l'occurrence visée), l'occurrence sinon.
      def completer_les_champs_absents!(entry, scope)
        source = %w[all following].include?(scope) ? series_for(entry).recordable : entry
        champs = params[:schedule_entry]
        CHAMPS_DE_FORMULAIRE.each do |champ|
          champs[champ] = source.public_send(champ) unless champs.key?(champ)
        end
      end

      # Le concern l'appelle pour recoller les champs date + heure séparés du
      # composant du design system. L'API reçoit des horodatages ISO 8601
      # entiers (`starts_at`, `ends_at`) : il n'y a rien à recoller.
      def combine_date_time!(*) = nil

      # L'hébergement et les repas passent par l'éditeur riche de l'écran : les pièces
      # et les blocs gardés (vidéo, cadre intégré…) du texte actuel reviennent tels quels,
      # rien d'autre ne s'attache (`CorpsRicheAvecPieces.resoudre`). Un texte que
      # l'éditeur ne sait pas relire reste en lecture seule pour l'écran.
      #
      # Série de séances : en portée « toutes » ou « suivantes », `entry` est l'entrée de
      # la SÉRIE, alors que l'écran a chargé (et renvoie) le texte de l'OCCURRENCE affichée.
      # Les jetons et les blocs bruts du client viennent donc de l'occurrence : résoudre
      # contre la seule série en perdrait en silence ceux qui n'y sont pas (ou ferait
      # revenir ceux que la personne n'a jamais vus). On résout contre l'inventaire RÉUNI
      # de l'occurrence affichée et de la série (même famille : aucun bloc étranger, et
      # `BlocsGardes.reunir` ne donne jamais plus d'exemplaires que l'un des deux corps ne
      # porte). Le 422 de non-relisibilité se juge, lui, sur le texte réellement servi à
      # l'écran, celui de l'occurrence. Sans `:id` (création), il n'y a qu'`entry`.
      def logistique_riche(entry, champ, html)
        affichee = params[:id].present? ? entry_recording.recordable : entry
        servi = affichee.public_send(champ)
        code = champ == :accommodation_info ? "accommodation_info_not_editable" : "meals_info_not_editable"
        exiger_corps_relisible!(code, champ.to_s, true, servi) if entry.persisted?
        return html if html.blank?

        existants = CorpsRicheAvecPieces.sgids_de(servi, entry.public_send(champ))
        CorpsRicheAvecPieces.resoudre(html.to_s, user: Current.user, hub: Current.hub, existants: existants)
      end

      def organizers_only = render_error("organizers_only", :forbidden)
      def meeting_running = render_error("meeting_running", :unprocessable_content)
      def not_a_meeting = render_error("not_a_meeting", :unprocessable_content)
      def meeting_state(e) = render_error("meeting_state", :unprocessable_content, reason: e.message)
    end
  end
end
