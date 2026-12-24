module Api
  module V1
    # Writing from the Mail space. An email leaves in the name of the team: only
    # the screen sends one, never a token, never someone borrowing an identity.
    class MailDeliveriesController < MailBaseController
      class Refused < StandardError
        attr_reader :code, :status

        def initialize(code, status = :unprocessable_content)
          @code = code
          @status = status
          super(code)
        end
      end

      rescue_from(Refused) { |e| render_error(e.code, e.status) }

      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_delivery, except: :create

      # POST {conversation_id | mailbox_id + subject, to, cc, body, files, then, waiting_until, send_at, seen_message_id}
      def create
        conversation = params[:conversation_id].present? ? space.conversations.find(params[:conversation_id]) : nil
        mailbox = conversation&.mailbox || space.open_mailboxes.find(params.require(:mailbox_id))
        raise Refused, "mailbox_inactive" unless mailbox.active?

        delivery = mailbox.deliveries.new(
          mail_conversation: conversation, author: Current.user, to_people: people(:to), cc_people: people(:cc),
          subject: conversation ? conversation.reply_subject : params[:subject].to_s.squish.truncate(500),
          body_text: params[:body].to_s.strip.truncate(200_000), then_status: params[:then] == "waiting" ? "waiting" : "done",
          waiting_until: reminder, send_at: MailDelivery::UNDO.from_now
        )
        at = hour
        raise Refused, "empty_body" if delivery.body_text.blank?
        raise Refused, "no_recipient" if delivery.to_people.empty?
        raise Refused, "too_many_recipients" if delivery.to_people.size + delivery.cc_people.size > MailDelivery::RECIPIENTS_MAX

        delivery.files.attach(blobs)
        in_turn(conversation, later: at) do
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
        return save.call if conversation.nil?

        conversation.with_lock do
          raise Refused.new("being_moved", :conflict) if conversation.moving?
          raise Refused.new("being_answered", :conflict) if conversation.deliveries.where(status: %w[queued sending]).exists?
          raise Refused.new("already_scheduled", :conflict) if later && conversation.deliveries.exists?(status: "scheduled")
          raise Refused.new("newer_message", :conflict) if conversation.latest_message&.id.to_i != params[:seen_message_id].to_i

          save.call
        end
      end

      def people(key)
        rows = params[key].is_a?(Array) ? params[key] : []
        rows.filter_map do |row|
          email = (row.respond_to?(:key?) ? row[:email] : row).to_s.strip.downcase
          next if email.blank?
          raise Refused, "invalid_address" unless email.match?(URI::MailTo::EMAIL_REGEXP) && email.length <= 254

          { "name" => row.respond_to?(:key?) ? Mailboxes::OutgoingEmail.clean_name(row[:name])&.truncate(200) : nil, "email" => email }
        end.uniq { |p| p["email"] }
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

      def blobs
        files = Array(params[:files]).map { |id| ApiDirectUpload.blob_for!(id, user: Current.user, hub: current_hub) }
        raise Refused, "too_large" if files.sum(&:byte_size) > MailDelivery::FILES_MAX

        files
      rescue ApiDirectUpload::Refused => e
        raise Refused, e.code
      end
    end
  end
end
