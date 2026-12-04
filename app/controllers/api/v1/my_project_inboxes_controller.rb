module Api
  module V1
    # v2: a project's « Transferts d'e-mails » (v1 `inboxes#show`) and the reader
    # of one forwarded e-mail (v1 `inbox_forwards#show`), resolved like the other
    # project pages (`ProjectHubResolution`). Reading only: comments, follow and
    # boosts stay on the recordings API (`POST /recordings/:id/comments` takes
    # `kind: "reply"` to answer the sender, as the v1 composer does).
    class MyProjectInboxesController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      def show
        in_project_hub do |project, hub|
          inbox = ProjectInbox.new(Current.user, project, hub)
          render json: { project_inbox: inbox.inbox_json(params[:id]) }
        end
      end

      # Opening a forward marks it read and counts as a visit, like v1.
      def forward
        in_project_hub do |project, hub|
          inbox = ProjectInbox.new(Current.user, project, hub)
          json = inbox.forward_json(params[:id])
          mark_read(inbox.forward!(params[:id]))
          render json: { project_inbox_forward: json }
        end
      end

      private

      # A comfort trace never fails the read.
      def mark_read(recording)
        recording.mark_read!(Current.user)
        RecordingVisit.touch_visit(user: Current.user, recording: recording)
      rescue StandardError
        nil
      end
    end
  end
end
