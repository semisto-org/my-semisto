module Api
  module V1
    # v2: the documents of a project's « Docs & fichiers » vaults. The React app
    # only knows the project id: the project resolves in ITS hub, which must be
    # one of mine, then in `Project.openable_by` of that hub (the v1 screen's
    # door). A document must live under a visible vault of the project
    # (`CoffresDuProjet`); anything else answers 404, like a missing project.
    #
    # Writing goes through the same model gestures as the v1 screen
    # (`Document.post!`, `Document#revise!`, `Draft.compose!`); a read-only
    # project answers 403 read_only_project. Archive, trash and comments stay on
    # the recordings API.
    class MyProjectDocumentsController < BaseController
      include ProjectHubResolution
      include RepriseDeBrouillon
      include NoteVocaleDuCorps

      before_action -> { require_scope!(:projecto) }

      # « Nouveau document » (`documents#new` in v1).
      def new
        in_project_hub do |project, hub|
          composer = DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id])
          json = composer.as_json
          # `draft_id`: reopen MY draft of this folder (`RepriseDeBrouillon`).
          draft = brouillon_repris(hub, "document", composer.vault)
          json = json.merge(draft: brouillon_json(draft)) if draft
          render json: { document_composer: json }
        rescue DocumentComposer::NotWritable
          render_read_only_project
        end
      end

      # Publish (`documents#create`), save a draft or schedule it, bound to the
      # folder, as v1 does (ISC-147/148/159).
      def create
        in_project_hub do |project, hub|
          composer = DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id])
          draft = brouillon_repris(hub, "document", composer.vault)
          next reprendre_brouillon(draft, hub, publie: :document, destination: composer.vault) if draft

          resoudre_les_fichiers_du_corps(hub)
          # Le brouillon ne garde que titre et corps (comme en v1) : une note vocale
          # ne part qu'avec la publication directe, et on le dit au lieu de la perdre.
          note = note_vocale_demandee(hub)
          action = params[:commit_action].presence || "publish"
          next render_error("voice_note_publish_only", :unprocessable_content, field: "voice_note") if note && action != "publish"

          case action
          when "publish"
            next render_error("title_required", :unprocessable_content) if params[:title].blank?

            # Tout ou rien : une note que le modèle refuse ne laisse pas un document publié.
            recording = ApplicationRecord.transaction do
              Document.post!(composer.vault, creator: Current.user, title: params[:title], body: params[:body].to_s,
                                             notify: params[:notify], notify_user_ids: params[:notify_user_ids]) do |rec|
                rec.recordable.update!(voice_note: note) if note
              end
            end
            render json: { document: { id: recording.id } }, status: :created
          when "draft" then save_draft(composer, hub, publish_at: nil)
          when "schedule"
            publish_at = Draft.publish_time_in(hub, params[:publish_at])
            next render_error("publish_at_required", :unprocessable_content) if publish_at.nil?
            next render_error("publish_at_past", :unprocessable_content) if publish_at <= Time.current

            save_draft(composer, hub, publish_at: publish_at)
          else
            render_error("invalid", :unprocessable_content, field: "commit_action")
          end
        rescue DocumentComposer::NotWritable
          render_read_only_project
        rescue NoteVocaleDuCorps::Refusee => e
          render_error(e.code, :unprocessable_content, field: "voice_note")
        rescue ActiveRecord::RecordInvalid => e
          refus_de_validation_de_la_note(e)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end
      end

      # The document page (`documents#show`): body, history, thread.
      def show
        in_project_hub do |project, hub|
          page = DocumentDuProjet.new(Current.user, project, hub, params[:id])
          note_visit(page.document)
          render json: { project_document: page.as_json }
        end
      end

      # Edit (`documents#update`, `Document#revise!`: the previous version is
      # kept). The body keeps its attached files, takes new ones (a direct upload,
      # `<action-text-attachment signed-id>`) and drops the ones the editor
      # removed (422 invalid_signed_id / upload_incomplete for a file that is not
      # the bearer's in this hub). A body with an element the editor cannot keep (v1 editor
      # content) stays in v1: 422 body_not_editable.
      def update
        in_project_hub do |project, hub|
          page = DocumentDuProjet.new(Current.user, project, hub, params[:id])
          next render_read_only_project unless project.writable_by?(Current.user)
          next render_error("title_required", :unprocessable_content) if params.key?(:title) && params[:title].blank?
          next render_error("body_not_editable", :unprocessable_content) if params.key?(:body) && !page.body_editable?

          doc = page.document.recordable
          note = note_vocale_demandee(hub)
          body = if params.key?(:body)
            # Les fichiers joints : gardés, neufs (envoi direct) ou retirés.
            CorpsRicheAvecPieces.resoudre(params[:body].to_s, user: Current.user, hub: hub, existants: CorpsRicheAvecPieces.sgids_de(doc.body))
          else
            doc.body&.body
          end
          # Comme la v1 : une nouvelle note remplace l'ancienne et gagne sur « Retirer ».
          # Tout ou rien : la version précédente n'est gardée que si la correction aboutit.
          ApplicationRecord.transaction do
            doc.revise!(author: Current.user, title: params[:title], body: body) do
              if note
                doc.update!(voice_note: note)
              elsif retirer_la_note_vocale?
                doc.voice_note.purge_later
              end
            end
          end
          render json: { project_document: DocumentDuProjet.new(Current.user, project, hub, page.document.id).as_json }
        rescue NoteVocaleDuCorps::Refusee => e
          render_error(e.code, :unprocessable_content, field: "voice_note")
        rescue ActiveRecord::RecordInvalid => e
          refus_de_validation_de_la_note(e)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end
      end

      private

      # New text: only the files I sent myself in this hub attach; a foreign sgid is dropped.
      def resoudre_les_fichiers_du_corps(hub)
        return unless params[:body].is_a?(String)

        params[:body] = CorpsRicheAvecPieces.resoudre(params[:body], user: Current.user, hub: hub)
      end

      def save_draft(composer, hub, publish_at:)
        return render_error("body_required", :unprocessable_content) if Nokogiri::HTML5.fragment(params[:body].to_s).text.strip.empty?

        draft = Draft.compose!(user: Current.user, hub: hub, kind: "document", destination: composer.vault,
                               title: params[:title], body: params[:body], publish_at: publish_at,
                               notify: params[:notify], notify_user_ids: params[:notify_user_ids])
        render json: { draft: { id: draft.id, publish_at: draft.publish_at&.iso8601 } }, status: :created
      end

      # Like `messages#show`: opening counts as a visit. A comfort trace never
      # fails the read.
      def note_visit(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording)
      rescue StandardError
        nil
      end
    end
  end
end
