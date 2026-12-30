module Api
  module V1
    # One's own bookmark on an email conversation; nobody else sees it.
    class MailBookmarksController < MailBaseController
      include BookmarkGestures

      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      def create = add_bookmark!(conversation)
      def destroy = remove_bookmark!(conversation)

      private

      def conversation = space.conversations.find(params[:id])
    end
  end
end
