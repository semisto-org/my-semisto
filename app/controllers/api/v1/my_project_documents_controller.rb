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
      before_action -> { require_scope!(:projecto) }

      # « Nouveau document » (`documents#new` in v1).
      def new
        in_project_hub do |project, hub|
          render json: { document_composer: DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id]).as_json }
        rescue DocumentComposer::NotWritable
          render_read_only_project
        end
      end

      # Publish (`documents#create`), save a draft or schedule it, bound to the
      # folder, as v1 does (ISC-147/148/159).
      def create
        in_project_hub do |project, hub|
          composer = DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id])
          case params[:commit_action].presence || "publish"
          when "publish"
            next render_error("title_required", :unprocessable_content) if params[:title].blank?

            recording = Document.post!(composer.vault, creator: Current.user, title: params[:title], body: params[:body].to_s,
                                                       notify: params[:notify], notify_user_ids: params[:notify_user_ids])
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
      # kept). A body that carries attachments cannot be rewritten from here
      # (422 body_not_editable): the app's editor would drop them.
      def update
        in_project_hub do |project, hub|
          page = DocumentDuProjet.new(Current.user, project, hub, params[:id])
          next render_read_only_project unless project.writable_by?(Current.user)
          next render_error("title_required", :unprocessable_content) if params.key?(:title) && params[:title].blank?
          next render_error("body_not_editable", :unprocessable_content) if params.key?(:body) && !page.body_editable?

          doc = page.document.recordable
          doc.revise!(author: Current.user, title: params[:title], body: params.key?(:body) ? params[:body].to_s : doc.body&.body)
          render json: { project_document: DocumentDuProjet.new(Current.user, project, hub, page.document.id).as_json }
        end
      end

      private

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

      def in_project_hub
        project = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: project.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          # The scope is judged in the PROJECT's hub, not only the token's.
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          yield Project.openable_by(Current.user, hub).where(is_template: false).find(project.id), hub
        end
      end
    end
  end
end
