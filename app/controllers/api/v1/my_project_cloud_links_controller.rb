module Api
  module V1
    # v2: the cloud links of a project's « Docs & fichiers » vaults
    # (`CloudLinksController` in v1, ISC-152/157, #817), resolved like the other
    # project pages (`ProjectHubResolution`). A link must live under a visible
    # vault of the project (`CoffresDuProjet`).
    #
    # Writing goes through the v1 model gestures (`CloudLink.post!`,
    # `CloudLink#revise!`); a read-only project answers 403 read_only_project.
    # Archive, trash and comments stay on the recordings API.
    class MyProjectCloudLinksController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      # « Lien cloud » in the « + Nouveau » menu (`cloud_links#new`): the folder,
      # who can be warned, and the services offered.
      def new
        in_project_hub do |project, hub|
          composer = DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id])
          render json: { cloud_link_composer: composer.as_json.merge(services: LienCloudDuProjet.services) }
        rescue DocumentComposer::NotWritable
          render_read_only_project
        end
      end

      # Add a link to a folder (`cloud_links#create`), with « En publiant,
      # prévenir… » as in v1 (#1079).
      def create
        in_project_hub do |project, hub|
          composer = DocumentComposer.new(Current.user, project, hub, vault_id: params[:vault_id])
          if (refus = link_field_error)
            next render_error(refus[0], :unprocessable_content, field: refus[1])
          end

          recording = CloudLink.post!(composer.vault, creator: Current.user, url: UrlWeb.normaliser(params[:url]), service: service_param,
                                                      notes: params[:notes].to_s, title: params[:title].to_s.strip,
                                                      notify: params[:notify], notify_user_ids: params[:notify_user_ids])
          render json: { cloud_link: { id: recording.id } }, status: :created
        rescue DocumentComposer::NotWritable
          render_read_only_project
        rescue ActiveRecord::RecordInvalid
          render_error("url_invalid", :unprocessable_content, field: "url")
        end
      end

      # The link page (`cloud_links#show`).
      def show
        in_project_hub do |project, hub|
          page = LienCloudDuProjet.new(Current.user, project, hub, params[:id])
          note_visit(page.lien)
          render json: { project_cloud_link: page.as_json }
        end
      end

      # Edit (`cloud_links#update`, `CloudLink#revise!`): url, service, title,
      # notes. Absent keys keep their value. Notes that carry attachments cannot
      # be rewritten from here (422 notes_not_editable).
      def update
        in_project_hub do |project, hub|
          page = LienCloudDuProjet.new(Current.user, project, hub, params[:id])
          next render_read_only_project unless project.writable_by?(Current.user)
          if (refus = link_field_error(partial: true))
            next render_error(refus[0], :unprocessable_content, field: refus[1])
          end
          next render_error("notes_not_editable", :unprocessable_content) if params.key?(:notes) && !page.notes_editable?

          link = page.lien.recordable
          link.revise!(actor: Current.user,
                       url: params.key?(:url) ? params[:url] : link.url,
                       service: params.key?(:service) ? service_param : link.service,
                       notes: params.key?(:notes) ? params[:notes].to_s : link.notes&.to_trix_html,
                       title: params.key?(:title) ? params[:title] : page.lien.title)
          render json: { project_cloud_link: LienCloudDuProjet.new(Current.user, project, hub, page.lien.id).as_json }
        rescue ActiveRecord::RecordInvalid
          render_error("url_invalid", :unprocessable_content, field: "url")
        end
      end

      private

      # The checks the model would make, under named codes: an address is
      # required and must be a web address; a service is one of v1's, or none.
      # Answers [code, field], or nil when the fields are fine.
      def link_field_error(partial: false)
        if !partial || params.key?(:url)
          url = UrlWeb.normaliser(params[:url])
          return [ "url_required", "url" ] if url.blank?
          return [ "url_invalid", "url" ] unless UrlWeb.sure(url)
        end
        return [ "invalid", "service" ] if params[:service].present? && !CloudLink::SERVICES.key?(params[:service].to_s)

        nil
      end

      def service_param = params[:service].presence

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
