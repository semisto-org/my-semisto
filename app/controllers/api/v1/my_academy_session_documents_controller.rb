module Api
  module V1
    # v2 : l'onglet « Documents » d'une session Academy (`/app/academy/sessions/:id/documents`),
    # jumeau de l'écran v1 `participant_lists/:id/documents` (`TrainingDocumentsController`).
    #
    # Lire : les documents GÉNÉRAUX, puis une section par séance dans l'ordre
    # chronologique, comme la v1 (`AcademySessionDocumentsResource`).
    # Déposer : `POST` ici avec les `signed_id` de `POST /direct_uploads` ; le
    # dépôt est celui de l'écran v1 et du portail (`TrainingDocumentDeposit`).
    # Renommer et retirer ont déjà leur porte : `PATCH /participant_lists/{id}/documents/{id}`
    # (`TrainingDocument#rename!`) et `DELETE /recordings/{id}` (la corbeille).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # la liste OUVRABLE, une activité `academy`, outil Formation éteint = 404.
    # Aucun grant. Déposer demande d'écrire dans le projet : 403 `read_only_project`.
    class MyAcademySessionDocumentsController < TrainingToolController
      def show
        list = list!
        render json: AcademySessionDocumentsResource.call(::Academio::PageSession.new(list), scope: visible_recordings, read_only: read_only?)
      end

      def create
        list = list!
        activity = list.bucket
        ensure_writable!(activity)

        # Comme le dépôt du formateur : un blob réservé en `training_document`
        # (200 Mo, la borne de la v1) ; les doublons du lot se fondent, et un blob
        # déjà attaché ailleurs est refusé (422 `upload_already_used`).
        blobs = Array(params[:files]).compact_blank.map(&:to_s).uniq
                                     .map { |signed_id| ApiDirectUpload.blob_for!(signed_id, user: Current.user, hub: current_hub, purpose: "training_document") }
        return render_error("upload_already_used", :unprocessable_content) if ActiveStorage::Attachment.exists?(blob_id: blobs.map(&:id))

        result = TrainingDocumentDeposit.call(activity: activity, uploader: Current.user, files: blobs,
                                              session_id: params[:session_id], name: params[:name])
        return render_error("deposit_refused", :unprocessable_content, message: result.error_message) unless result.ok?

        render json: { count: result.count, documents: result.documents.map { |d| { recording_id: d.recording.id, name: d.name } } }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      private

      def list!
        @list ||= begin
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
          raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

          list
        end
      end

      def read_only? = !list!.bucket.writable_by?(Current.user)
    end
  end
end
