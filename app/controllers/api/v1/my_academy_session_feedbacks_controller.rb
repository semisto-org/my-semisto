module Api
  module V1
    # v2 : la sous-page « Retours de séance » d'une session Academy
    # (`/app/academy/sessions/:id/feedback`), jumelle de l'écran v1
    # `participant_lists/session_feedbacks` (`ParticipantLists::SessionFeedbacksController`).
    #
    # Lecture : les séances datées de la formation, dans l'ordre chronologique, et
    # sous chacune ses retours, du plus récent au plus ancien. Écriture : « Noter une
    # séance » (note 1 à 5, commentaire, recommandation), composé par la spine comme
    # en v1 (`Recording.compose!`, bucket = l'activité, parent = la séance notée).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`, la
    # liste OUVRABLE, une activité `academy`, outil Formation éteint = 404. Aucun
    # grant. Noter demande d'écrire dans le projet : 403 `read_only_project`.
    # La séance notée est re-cherchée dans CETTE activité : une séance d'ailleurs = 404.
    class MyAcademySessionFeedbacksController < TrainingToolController
      def show
        list = list!
        render json: AcademySessionFeedbackResource.call(::Academio::PageSession.new(list), scope: openable_recordings, reading: reading?)
      end

      def create
        list = list!
        activity = list.bucket
        ensure_writable!(activity)
        class_session = AcademySessionFeedbackResource.class_sessions(activity, openable_recordings).find(params.require(:class_session_id)).recordable
        back = SessionFeedback.new(schedule_entry: class_session, rating: Integer(params[:rating].to_s.strip, 10, exception: false), comment: params[:comment].to_s.strip,
                                     would_recommend: recommendation_text(params[:would_recommend]))
        # Validé AVANT la composition, comme en v1 : une note hors barème se dit
        # ici, nommée, sans traverser l'autosave de `compose!`.
        return render_error("invalid", :unprocessable_content, field: "rating", messages: back.errors.full_messages) unless back.valid?

        rec = Recording.compose!(bucket: activity, creator: Current.user, parent: class_session.recording, recordable: back,
                                 title: I18n.t("training.feedbacks.record_title", session: class_session.recording.title))
        render json: { return_to: { id: rec.id } }, status: :created
      end

      private

      def list!
        @selected_list ||= begin
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
          raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

          list
        end
      end

      def reading? = !list!.bucket.writable_by?(Current.user)

      # Non renseignée : nil (la case v1 envoie "" quand elle n'est pas cochée).
      def recommendation_text(raw)
        return nil if raw.nil? || raw == ""

        ActiveModel::Type::Boolean.new.cast(raw)
      end
    end
  end
end
