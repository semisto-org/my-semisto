module Api
  module V1
    # « Faire relire »: an email its author gives a colleague to read before it
    # leaves. Whoever opens the shared mailboxes reads it; only the one whose turn
    # it is writes in it. It leaves like any other (`MailDeliveriesController`).
    class MailReviewsController < MailBaseController
      include MailWriting

      before_action :require_screen!
      before_action(except: :show) { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_review, except: :create

      def show = render(json: opened)

      # POST {conversation_id | mailbox_id + subject, reviewer_id, note, to, cc, bcc, body, files, draft_id + draft_version}
      def create
        conversation = params[:conversation_id].present? ? space.conversations.find(params[:conversation_id]) : nil
        raise Refused, "personal_mailbox" if conversation&.personal?

        mailbox = conversation ? nil : space.mailboxes.find(params.require(:mailbox_id))
        draft = written_draft
        @review = MailReview.new(mail_conversation: conversation, mailbox: mailbox, author: Current.user)
        in_turn(conversation) do
          take!(draft) if draft
          ask(draft)
          draft&.finish!
          conversation&.nova_draft&.destroy!
        end
        render json: opened, status: :created
      end

      # Once more, by its author.
      def ask_again
        turn!(asked: false) { ask }
        render json: opened
      end

      def approve
        turn!(asked: true) { @review.approve!(email(@review)) }
        render json: opened
      end

      def take_back
        @review.with_lock do
          raise Refused.new("not_yours", :forbidden) unless @review.author_id == Current.user.id
          raise Refused.new("not_your_turn", :conflict) unless @review.asked? && still_here?

          @review.take_back!
        end
        render json: opened
      end

      # Given up: the email and what was said about it are gone.
      def destroy
        turn!(asked: false) do
          @review.withdraw!
          @review.destroy!
        end
        head :no_content
      end

      # → how many of my notifications about it are now read.
      def seen = render(json: { notifications_read: MailNotice.seen!(@review, Current.user) })

      private

      def set_review
        @review = space.reviews.find(params[:id])
      end

      def opened = { review: MailReviewResource.new(@review, viewer: Current.user).as_json, comments: space.comments(@review) }

      def ask(kept = @review)
        reviewer = space.people.where.not(id: Current.user.id).find_by(id: params[:reviewer_id])
        raise Refused, "invalid_reviewer" if reviewer.nil?

        @review.ask!(reviewer: reviewer, note: params[:note].to_s.strip.truncate(MailReview::NOTE_MAX), email: email(kept))
      end

      # One review at a time in a conversation.
      def in_turn(conversation, &ask)
        return MailReview.transaction(&ask) if conversation.nil?

        conversation.with_lock do
          raise Refused.new("being_moved", :conflict) if conversation.moving?
          raise Refused.new("in_review", :conflict) if conversation.review

          ask.call
        end
      end

      def turn!(asked:)
        @review.with_lock do
          raise Refused.new("not_your_turn", :conflict) unless @review.asked? == asked && @review.held_by?(Current.user) && still_here?

          yield
        end
      end

      # Its email is not leaving.
      def still_here? = MailReview.standing.exists?(@review.id)
    end
  end
end
