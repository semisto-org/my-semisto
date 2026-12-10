module Api
  module V1
    # v2: the files of a project's « Docs & fichiers » vaults (`UploadsController`
    # in v1), resolved like the other project pages (`ProjectHubResolution`). A
    # file must live under a visible vault of the project (`CoffresDuProjet`).
    #
    # Bytes never travel through these endpoints: the client reserves each file
    # with POST /direct_uploads (in the project's hub), PUTs it, then hands the
    # `signed_id` here. `ApiDirectUpload.blob_for!` only accepts a blob reserved
    # by ME for THIS hub, whose bytes have arrived. A file above 100 MB is
    # reserved with the `project_upload` purpose (up to the v1 cap,
    # `Upload::STANDALONE_MAX_BYTES`); such a blob attaches here only, to an
    # Upload, and an ordinary blob (100 MB at most) still works.
    #
    # Writing goes through the v1 model gestures (`Recording.compose!`,
    # `Upload#replace_with!`); a read-only project answers 403 read_only_project.
    # Archive, trash and comments stay on the recordings API.
    class MyProjectUploadsController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      # v1 drops twelve photos in one go (#815); so does this, with a bound.
      MAX_FILES = 50

      # The file page (`uploads#show`).
      def show
        in_project_hub do |project, hub|
          page = FichierDuProjet.new(Current.user, project, hub, params[:id])
          note_visit(page.fichier)
          render json: { project_upload: page.as_json }
        end
      end

      # Add files to a folder (`uploads#create`). One file failing does not
      # undo the others (#815): each lands in its own transaction, and the
      # answer names the ones that did not.
      def create
        in_project_hub do |project, hub|
          next render_read_only_project unless project.writable_by?(Current.user)

          vault = CoffresDuProjet.new(project, hub).dossier!(params[:vault_id])
          ids = Array(params[:signed_ids]).compact_blank
          next render_error("files_required", :unprocessable_content) if ids.empty?
          next render_error("too_many_files", :unprocessable_content, max: MAX_FILES) if ids.size > MAX_FILES

          poses, echecs = deposer(vault, ids, hub)
          corps = { uploads: poses.map { { id: _1.id, title: _1.title } }, failures: echecs }
          next render json: corps, status: :created if poses.any?

          # Nothing landed: an error, which still names each file's reason.
          render json: { error: { code: "no_file_added" }, **corps }, status: :unprocessable_content
        end
      end

      # Rename and annotate (`uploads#update`): title, caption, notes. Notes keep their attachments
      # of any kind (`CorpsRicheAvecPieces`); only a body the editor would strip
      # (a raw video, an embedded frame) is refused (422 notes_not_editable).
      def update
        in_project_hub do |project, hub|
          page = FichierDuProjet.new(Current.user, project, hub, params[:id])
          next render_read_only_project unless project.writable_by?(Current.user)
          next render_error("title_required", :unprocessable_content) if params.key?(:title) && params[:title].to_s.strip.empty?
          next render_error("notes_not_editable", :unprocessable_content) if params.key?(:notes) && !page.notes_editable?

          recording = page.fichier
          upload = recording.recordable
          Recording.transaction do
            recording.update!(title: params[:title].to_s.strip) if params.key?(:title)
            upload.caption = params[:caption].to_s.strip.presence if params.key?(:caption)
            # Les pièces des notes : gardées, neuves (envoi direct) ou retirées.
            upload.notes = CorpsRicheAvecPieces.resoudre(params[:notes].to_s, user: Current.user, hub: hub, existants: CorpsRicheAvecPieces.sgids_de(upload.notes)) if params.key?(:notes)
            upload.save!
          end
          recording.record_event!(actor: Current.user, action: "updated")
          render json: { project_upload: FichierDuProjet.new(Current.user, project, hub, recording.id).as_json }
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "notes")
        end
      end

      # « Remplacer par une nouvelle version » (`uploads#replace`): the current
      # file is kept as a version, the new one takes its place.
      def replace
        in_project_hub do |project, hub|
          page = FichierDuProjet.new(Current.user, project, hub, params[:id])
          next render_read_only_project unless project.writable_by?(Current.user)

          blob = ApiDirectUpload.blob_for!(params.require(:signed_id), user: Current.user, hub: hub, purpose: ApiDirectUpload::PROJECT_UPLOAD_PURPOSE)
          page.fichier.recordable.replace_with!(blob, author: Current.user)
          page.fichier.record_event!(actor: Current.user, action: "updated")
          render json: { project_upload: FichierDuProjet.new(Current.user, project, hub, page.fichier.id).as_json }
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content)
        rescue ActiveRecord::RecordInvalid
          render_error("too_large", :unprocessable_content)
        end
      end

      private

      def deposer(vault, ids, hub)
        poses = []
        echecs = []
        ids.each do |signed_id|
          blob = ApiDirectUpload.blob_for!(signed_id, user: Current.user, hub: hub, purpose: ApiDirectUpload::PROJECT_UPLOAD_PURPOSE)
          Recording.transaction do
            recording = Recording.compose!(bucket: vault.bucket, creator: Current.user, parent: vault,
                                           recordable: Upload.new(caption: params[:caption].to_s.strip.presence),
                                           title: blob.filename.to_s)
            recording.recordable.file.attach(blob)
            recording.recordable.save!
            recording.record_event!(actor: Current.user, action: "created")
            poses << recording
          end
        rescue Project::ReadOnlyAccess
          # Not one file failing: the whole gesture is refused (#1170).
          raise
        rescue ApiDirectUpload::Refused => e
          echecs << { signed_id: signed_id, code: e.code }
        rescue ActiveRecord::RecordInvalid
          echecs << { signed_id: signed_id, filename: blob&.filename.to_s, code: "too_large" }
        end
        [ poses, echecs ]
      end

      def note_visit(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording)
      rescue StandardError
        nil
      end
    end
  end
end
