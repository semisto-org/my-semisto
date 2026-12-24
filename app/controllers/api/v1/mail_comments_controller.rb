module Api
  module V1
    # What the team says to itself under an email. Nobody comments, nor corrects
    # a comment, in someone else's name.
    class MailCommentsController < MailBaseController
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_comment, except: :create

      # POST /mail/conversations/:id/comments {body} ; « @Nova » : her comment comes next.
      # POST /mail/reviews/:review_id/comments, under a new email being read.
      def create
        place = params[:review_id] ? space.reviews.find(params[:review_id]) : space.conversations.includes(:mailbox).find(params[:id])
        return render_error("personal_mailbox", :unprocessable_content) if place.mailbox.personal?

        comment = place.comments.new(creator: Current.user, body: body)
        return render_error("invalid_body", :unprocessable_content) unless comment.save

        comment.tell!
        render json: { comment: resource(comment) }, status: :created
      end

      def update
        return render_error("invalid_body", :unprocessable_content) unless @comment.rewrite(body)

        render json: { comment: resource(@comment) }
      end

      def destroy
        @comment.destroy!
        head :no_content
      end

      private

      def set_comment
        @comment = MailComment.where(mail_conversation_id: space.conversations.select(:id)).or(MailComment.where(mail_review_id: space.reviews.select(:id))).find(params[:id])
        # What Nova said, anyone may remove.
        mine = @comment.creator_id == Current.user.id || (action_name == "destroy" && @comment.creator&.ai?)
        render_error("not_yours", :forbidden) unless mine
      end

      def body = params[:body].to_s.strip
      def resource(comment) = MailCommentResource.new(comment, viewer: Current.user).as_json
    end
  end
end
