module Api
  module V1
    # v2 : la page d'une session Academy, onglets « Inscrit·es » et « Aperçu »
    # (`GET /api/v1/my/academy/sessions/:id`, `:id` = recording de la
    # ParticipantList), pour l'écran React `/app/academy/sessions/:id`.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`ParticipantListsController#show`), pas
    # celle de la lentille : scope `projecto` (membre du hub) et la liste
    # OUVRABLE par la personne (`openable_recordings`, comme `visible_recording!`),
    # outil éteint dans le hub = 404 (ISC-838 : un coordinateur n'a pas à porter
    # `academio` pour gérer SA formation). Une session simplement lisible sort en
    # `reading: true`, sans geste, comme l'écran v1 (ISC-1072).
    class MyAcademySessionsController < TrainingToolController
      def show
        list = session_list!
        reading = !list.bucket.writable_by?(Current.user)
        page = ::Academio::PageSession.new(list)
        render json: AcademySessionResource.new(page, params: { reading: reading, base_url: request.base_url }).serialize
      end

      # L'onglet « Aperçu » (v1 `ParticipantLists::OverviewsController#show`) :
      # même garde que l'onglet « Inscrit·es ». Les séances sont celles que la
      # personne VOIT (`visible_recordings`), annulées comprises, comme en v1.
      def preview
        list = session_list!
        activity = list.bucket
        class_sessions = visible_recordings.active
                                    .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
                                    .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                                    .where("se.starts_at IS NOT NULL")
                                    .order(Arel.sql("se.starts_at ASC"))
                                    .preload(:recordable)
                                    .to_a
        page = Preview.new(list, activity, ::Academio::SessionHeader.new(list), class_sessions,
                          activity.tools.find_by(kind: "schedule")&.root_recording,
                          !activity.writable_by?(Current.user))
        render json: AcademySessionPreviewResource.new(page).serialize
      end

      # Ajouter une séance (v1 `schedule_entries#new` sur le Calendrier du
      # projet) : les valeurs par défaut du composer v1, une heure plus tard,
      # pour une heure. Sans Calendrier, rien à ajouter : 404.
      def new_class_session
        list = session_list!
        calendar = calendar!(list.bucket)
        start = Time.current.change(min: 0) + 1.hour # v1 `ScheduleEntryComposition#default_start`
        render_class_session(list, calendar, nil, ScheduleEntry.new(starts_at: start, ends_at: start + 1.hour))
      end

      # Modifier une séance (v1 `schedule_entries#edit`) : une séance de CETTE
      # session, que la personne voit (`visible_recordings`, comme la v1), et
      # pas à la corbeille.
      def class_session
        list = session_list!
        recording = visible_recordings.active
                                      .where(recordable_type: "ScheduleEntry", bucket_id: list.bucket_id)
                                      .find(params[:class_session_id])
        render_class_session(list, recording.parent, recording, recording.recordable)
      end

      # L'onglet « Bilan » (v1 `ParticipantLists::FinancesController#show`) : même
      # garde que l'onglet « Inscrit·es », SANS grant (le coordinateur lit le
      # bilan de SA formation par appartenance au projet). Lecture pure.
      def finances
        list = session_list!
        page = ::Academio::PageSession.new(list)
        report = ::Academio::ActivityFinancialReport.for(list.bucket)
        render json: AcademySessionFinancesResource.call(page, report, user: Current.user, hub: current_hub,
                                                                writable: list.bucket.writable_by?(Current.user))
      end

      # The « Budget » tab (2026-12-24): planned costs, real ones, and the result
      # expected at the end. Same guard as « Bilan ». Read only; the planned costs
      # are written through /projects/:id/budget_lines.
      def budget
        list = session_list!
        render json: AcademySessionBudgetResource.call(::Academio::PageSession.new(list), ::Academio::SessionBudget.new(list.bucket),
                                                       user: Current.user, hub: current_hub, writable: list.bucket.writable_by?(Current.user))
      end

      # The « Déroulement » tab (2026-12-30): the programme, day by day. Same guard;
      # written through /projects/:id/program_items.
      def program
        list = session_list!
        class_sessions = visible_recordings.active.where(recordable_type: "ScheduleEntry", bucket_id: list.bucket_id)
                                    .preload(:recordable).sort_by { |r| r.recordable.starts_at || Time.zone.at(0) }
        render json: AcademySessionProgramResource.call(::Academio::PageSession.new(list), ::Academio::SessionProgram.new(list.bucket, class_sessions: class_sessions),
                                                        writable: list.bucket.writable_by?(Current.user))
      end

      # Weekly Academy 2026-12-16 — le parcours d'inscription de la session :
      # visiteurs de sa page semisto.org et de son formulaire (Plausible),
      # inscriptions (My Semisto), sources. Même garde que l'onglet « Inscrit·es ».
      def funnel
        render json: ::Academio::RegistrationFunnel.call(session_list!)
      end

      # La fiche d'UNE inscription de la session (v1 `participants#edit`) : une
      # inscription de CETTE liste que la personne peut ouvrir, 404 sinon (un id
      # d'une autre session ou d'un autre hub). Simplement lisible : `writable`
      # faux, l'écran n'offre aucun geste, comme pour l'onglet « Inscrit·es ».
      def registration
        list = session_list!
        recording = openable_recordings.where(recordable_type: "Participant", parent_id: list.id).find(params[:registration_id])
        render json: AcademyRegistrationResource.call(recording, writable: list.bucket.writable_by?(Current.user),
                                                                 user: Current.user, base_url: request.base_url)
      end

      private

      Preview = Data.define(:list, :activity, :header, :class_sessions, :calendar, :reading)
      ClassSession = Data.define(:list, :activity, :header, :calendar, :recording, :entry, :reading)

      def render_class_session(list, calendar, recording, entry)
        activity = list.bucket
        page = ClassSession.new(list, activity, ::Academio::SessionHeader.new(list), calendar, recording, entry,
                          !activity.writable_by?(Current.user))
        render json: AcademyClassSessionResource.new(page).serialize
      end

      def calendar!(activity)
        activity.tools.find_by(kind: "schedule")&.root_recording || raise(ActiveRecord::RecordNotFound)
      end

      def session_list!
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

        list
      end
    end
  end
end
