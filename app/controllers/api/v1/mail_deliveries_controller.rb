module Api
  module V1
    # Writing from the Mail space. An email leaves in the name of the team: only
    # the screen sends one, never a token, never someone borrowing an identity.
    class MailDeliveriesController < MailBaseController
      include MailWriting

      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_delivery, except: :create

      # POST {conversation_id | mailbox_id + subject, to, cc, bcc, body, files, then, waiting_until, send_at, seen_message_id, review_id, draft_id + draft_version, forward_message_id}
      def create
        review = params[:review_id].present? ? space.reviews.find(params[:review_id]) : nil
        draft = review ? nil : written_draft
        kept = review || draft
        conversation = kept&.mail_conversation || (space.conversations.find(params[:conversation_id]) if params[:conversation_id].present? && kept.nil?)
        forwards = space.messages.find(params[:forward_message_id]) if params[:forward_message_id].present? && kept.nil? && conversation.nil?
        mailbox = (review || conversation || forwards)&.mailbox || space.open_mailboxes.find(params.require(:mailbox_id))
        raise Refused, "mailbox_inactive" unless mailbox.active?
        raise Refused.new("being_moved", :conflict) if forwards&.mail_conversation&.moving?

        # The original speaks for itself.
        written = email(kept, blank: forwards.present?)
        raise Refused, "too_large" if forwards && written[:files].sum(&:byte_size) + forwards.pictures.values.sum(&:byte_size) > MailDelivery::FILES_MAX

        delivery = mailbox.deliveries.new(
          **written.except(:subject, :files), mail_conversation: conversation, mail_review: review, mail_draft: draft, forwards: forwards, author: Current.user,
          subject: conversation ? conversation.reply_subject : written[:subject], then_status: params[:then] == "waiting" ? "waiting" : "done",
          waiting_until: reminder, send_at: MailDelivery::UNDO.from_now
        )
        at = hour
        raise Refused, "no_recipient" if delivery.to_people.empty? && delivery.bcc_people.empty?

        delivery.files.attach(written[:files])
        in_turn(conversation, later: at) do
          if review
            raise Refused.new("not_your_turn", :conflict) unless review.lock!.held_by?(Current.user) && MailReview.standing.exists?(review.id)

            # Taken back, it is there as it was sent.
            review.update!(written)
          elsif draft
            take!(draft)
            draft.update!(written.merge(version: draft.version + 1, mailbox: conversation ? nil : mailbox))
          end
          delivery.last_seen = conversation&.latest_message
          delivery.save!
          conversation&.nova_draft&.destroy!
        end
        at ? delivery.schedule!(at) : delivery.queue!
        render json: { delivery: resource(delivery) }, status: :created
      end

      # Taken back: the whole email returns, to go on writing it.
      def destroy
        raise Refused.new("not_yours", :forbidden) unless @delivery.author_id == Current.user.id
        raise Refused.new("too_late", :conflict) unless @delivery.cancel!

        render json: { delivery: resource(@delivery) }
      end

      # Any colleague may send again what was stopped, or now what waits for its hour.
      def retry
        raise Refused.new("too_late", :conflict) unless @delivery.retry!

        render json: { delivery: resource(@delivery) }
      end

      private

      def set_delivery
        @delivery = MailDelivery.where(mailbox_id: space.open_mailboxes.select(:id)).find(params[:id])
      end

      def resource(delivery) = MailDeliveryResource.new(delivery, viewer: Current.user).as_json

      # One answer at a time, and only to what its author has read.
      def in_turn(conversation, later:, &save)
        return MailDelivery.transaction(&save) if conversation.nil?

        conversation.with_lock do
          raise Refused.new("being_moved", :conflict) if conversation.moving?
          raise Refused.new("being_answered", :conflict) if conversation.deliveries.where(status: %w[queued sending]).exists?
          raise Refused.new("already_scheduled", :conflict) if later && conversation.deliveries.exists?(status: "scheduled")
          raise Refused.new("newer_message", :conflict) if conversation.latest_message&.id.to_i != params[:seen_message_id].to_i

          save.call
        end
      end

      def reminder
        return nil if params[:then] != "waiting" || params[:waiting_until].blank?

        Date.iso8601(params[:waiting_until].to_s).tap { |date| raise Refused, "invalid_date" unless date.future? }
      rescue Date::Error
        raise Refused, "invalid_date"
      end

      # « Envoyer plus tard »: a day and an hour here, « 2027-01-04T08:00 ».
      def hour
        return nil if params[:send_at].blank?

        at = Time.zone.iso8601(params[:send_at].to_s)
        raise Refused, "invalid_hour" unless at.between?(1.minute.from_now, MailDelivery::LATEST.from_now)

        at
      rescue ArgumentError
        raise Refused, "invalid_hour"
      end
    end
  end
end
