module Api
  module V1
    class MailConversationsController < MailBaseController
      # The latest emails come with their body, the older ones are opened one by one.
      BODIES = 3

      before_action :set_conversation, except: :index

      def index
        view = MailSpace::VIEWS.include?(params[:view]) ? params[:view] : "mine"
        render json: space.list(view: view, status: params[:status], mailbox_id: params[:mailbox_id], query: params[:q], before: params[:before],
                                commented: ActiveModel::Type::Boolean.new.cast(params[:commented]), newsletter_id: params[:newsletter_id])
      end

      def show
        messages = @conversation.messages.visible.includes(:mail_attachments, :author).order(:sent_at, :id).to_a
        with_body = messages.last(BODIES).map(&:id)
        render json: { conversation: space.present([ @conversation ]).first, reply: @conversation.reply_to, presences: space.presences(@conversation),
                       deliveries: space.deliveries(@conversation.deliveries), comments: space.comments(@conversation), nova_draft: space.nova_draft(@conversation), review: reviewed, drafts: drafted,
                       transfers: space.transfers(@conversation), forwards: space.forwards(@conversation), newsletter: space.newsletter(@conversation), strangers: strangers(messages), tasks: space.tasks(@conversation),
                       messages: messages.map { |m| MailMessageResource.new(m, body: with_body.include?(m.id)).as_json } }
      end

      # PATCH {status?, waiting_until?, assignee_id?}
      def update
        attributes = params.permit(:status, :waiting_until, :assignee_id)
        if attributes.key?(:assignee_id)
          return render_error("personal_mailbox", :unprocessable_content) if @conversation.personal?

          assignee = attributes[:assignee_id].presence && space.people.find(attributes[:assignee_id])
          @conversation.assign!(assignee, by: Current.user)
        end
        if attributes.key?(:status)
          return render_error("invalid_date", :unprocessable_content) if (date = waiting_until(attributes)) == :invalid

          @conversation.change_status!(attributes[:status], waiting_until: date)
        end
        render json: { conversation: space.present([ @conversation ]).first }
      end

      # Reading in someone else's name leaves no trace.
      def read
        @conversation.read_by!(Current.user) unless impersonating?
        head :no_content
      end

      def unread
        @conversation.unread_by!(Current.user) unless impersonating?
        head :no_content
      end

      # PUT {writing} → who else is here, and how many of my notifications about it
      # are now read. Looking in someone else's name is not said.
      def presence
        cleared = 0
        unless impersonating?
          @conversation.seen_by!(Current.user, writing: ActiveModel::Type::Boolean.new.cast(params[:writing]) || false)
          cleared = MailNotice.seen!(@conversation, Current.user)
        end
        render json: { presences: space.presences(@conversation), notifications_read: cleared }
      end

      def leave
        @conversation.presences.where(user: Current.user).delete_all unless impersonating?
        head :no_content
      end

      private

      def set_conversation
        @conversation = space.conversations.includes(:mailbox, :assignee).find(params[:id])
      end

      def reviewed = space.reviews.standing.find_by(mail_conversation: @conversation)&.then { |r| space.review(r) }

      def drafted = space.drafts.standing.where(mail_conversation: @conversation).recent_first.map { |d| MailDraftResource.new(d).as_json }

      # Whom one may add to the contacts.
      def strangers(messages)
        return [] if @conversation.newsletter || !@current_api_token.scope?(:contacto, Current.hub)

        MailContacts.new(current_hub).strangers(messages)
      end

      def waiting_until(attributes)
        return nil if attributes[:waiting_until].blank?

        date = Date.iso8601(attributes[:waiting_until].to_s)
        date.future? ? date : :invalid
      rescue Date::Error
        :invalid
      end
    end
  end
end
