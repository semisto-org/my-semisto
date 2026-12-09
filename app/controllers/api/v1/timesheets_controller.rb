module Api
  module V1
    # #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS d'une réunion, par la
    # spine : `POST /recordings/{id}/timesheets`, où `{id}` est le recording de
    # l'événement. Patron des annexes de réunion (agenda_items, meeting_actions)
    # — le geste s'expose par SON recording, jamais en ressource parallèle.
    #
    # Les gardes vivent AU MODÈLE (`ScheduleEntry#compose_group_timesheets!`) :
    # ce contrôleur les TRADUIT, il ne les réécrit pas. Un jeton dont le porteur
    # n'organise pas la réunion repart en 403, quelle que soit la porte
    # empruntée — écran, API ou console passent par la même méthode.
    class TimesheetsController < BaseController
      before_action { require_scope!(:projecto) }

      def create
        recordings = entry.compose_group_timesheets!(
          by: Current.user, hours: params[:hours],
          description: params[:description], people: people_param
        )
        # `RecordingResource` porte sa clé racine (`recordings` au pluriel) : la
        # réponse a exactement la forme d'un index de recordings, pas une seconde
        # forme à apprendre pour un client.
        render json: RecordingResource.new(recordings).serialize, status: :created
      rescue ScheduleEntry::NotOrganizerError
        render_error("not_organizer", :forbidden)
      rescue ScheduleEntry::TimeTrackingDisabledError
        render_error("time_tracking_disabled", :unprocessable_content)
      rescue ScheduleEntry::MeetingStateError
        render_error("meeting_state", :unprocessable_content)
      rescue ScheduleEntry::GroupTimesheetError => e
        render_error("invalid", :unprocessable_content, messages: [ e.message ])
      end

      # ISC-1449 — LA CORRECTION du lot, par la même porte que la modale de
      # l'écran : `PATCH /recordings/{id}/timesheets`. Mêmes gardes (au modèle),
      # même corps que le POST ; les lignes déjà pointées sont mises à jour, les
      # nouvelles personnes ajoutées, les personnes absentes de `people` mises à
      # la corbeille du projet. Répond `{ updated, created, trashed }` en nombres.
      def update
        bilan = entry.update_group_timesheets!(
          by: Current.user, hours: params[:hours],
          description: params[:description], people: people_param
        )
        render json: { updated: bilan[:updated].size, created: bilan[:created].size, trashed: bilan[:trashed].size }
      rescue ScheduleEntry::NotOrganizerError
        render_error("not_organizer", :forbidden)
      rescue ScheduleEntry::TimeTrackingDisabledError
        render_error("time_tracking_disabled", :unprocessable_content)
      rescue ScheduleEntry::MeetingStateError
        render_error("meeting_state", :unprocessable_content)
      rescue ScheduleEntry::GroupTimesheetError => e
        render_error("invalid", :unprocessable_content, messages: [ e.message ])
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      # `people: [{ user_id, kilometers, billable, beyond_package }]`. Normalisé
      # ICI, dans la même forme que l'écran : le modèle reçoit la même liste des
      # deux côtés, donc il applique les mêmes bornes sans avoir à deviner d'où
      # ça vient. `billable` vaut VRAI par défaut, comme la colonne et comme le
      # tiroir ; `beyond_package` vaut FAUX (#1242) — et posé sans `billable`,
      # il fait repartir TOUT le lot en 422 avec sa phrase plutôt que d'être
      # corrigé en douce : le geste est transactionnel, il n'écrit pas à moitié.
      def people_param
        brut = params[:people]
        brut = brut.to_unsafe_h if brut.respond_to?(:to_unsafe_h)
        # Une liste, ou une grappe indexée par id — les deux formes arrivent
        # selon l'encodage du client, et aucune ne mérite un 500. Ce qui n'est
        # pas une ligne (un `people[]=` vide) est simplement ignoré : le modèle
        # dira « aucune personne » plutôt qu'une trace de pile.
        lignes = brut.is_a?(Hash) ? brut.values : Array(brut)
        lignes.filter_map do |ligne|
          ligne = ligne.to_unsafe_h if ligne.respond_to?(:to_unsafe_h)
          next unless ligne.is_a?(Hash)

          ligne = ligne.symbolize_keys
          { user_id: ligne[:user_id].to_i,
            kilometers: ligne[:kilometers].presence || 0,
            billable: ligne[:billable].nil? || ActiveModel::Type::Boolean.new.cast(ligne[:billable]),
            beyond_package: ActiveModel::Type::Boolean.new.cast(ligne[:beyond_package]) == true }
        end
      end
    end
  end
end
