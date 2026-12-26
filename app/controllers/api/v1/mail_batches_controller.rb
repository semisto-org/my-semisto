module Api
  module V1
    # The same gesture on several conversations of the Mail space at once. Each
    # one stands on its own: what is refused for one does not stop the others.
    class MailBatchesController < MailBaseController
      MAX = 100
      # Someone given fifty conversations is not rung fifty times.
      RINGS = 3

      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      # POST /mail/batch {conversation_ids, status?, assignee_id?, mailbox_id?, undo_transfer?, bin?, restore?}
      def create
        ids = Array(params[:conversation_ids]).map(&:to_i).uniq
        return render_error("too_many", :unprocessable_content) if ids.size > MAX
        return render_error("invalid_status", :unprocessable_content) if params.key?(:status) && !params[:status].in?(%w[to_handle done])

        return render_error("invalid_bin", :unprocessable_content) if params.key?(:bin) && !params[:bin].in?(MailBin::BINS)

        @mailbox = space.mailboxes.find(params[:mailbox_id]) if params[:mailbox_id].present?
        @assignee = space.people.find(params[:assignee_id]) if params[:assignee_id].present?
        found = (restoring? ? space.binned : space.conversations).includes(:mailbox, :assignee).where(id: ids).index_by(&:id)
        refused = []
        done = ids.select.with_index do |id, i|
          conversation = found[id] or raise MailConversation::Refused, "gone"
          change(conversation, quiet: i >= RINGS)
          true
        rescue MailConversation::Refused => e
          refused << { id: id, code: e.message }
          false
        end
        render json: { done: done, refused: refused }
      end

      private

      def restoring? = ActiveModel::Type::Boolean.new.cast(params[:restore])

      def change(conversation, quiet:)
        return conversation.restore! if restoring?
        return conversation.bin!(params[:bin], by: Current.user) if params.key?(:bin)

        MailTransfer.undo!(conversation, by: Current.user) if ActiveModel::Type::Boolean.new.cast(params[:undo_transfer])
        MailTransfer.start!(conversation, to: @mailbox, by: Current.user) if @mailbox
        raise MailConversation::Refused, "personal_mailbox" if params.key?(:assignee_id) && conversation.personal? && @assignee
        conversation.assign!(@assignee, by: Current.user, quiet: quiet) if params.key?(:assignee_id)
        conversation.change_status!(params[:status]) if params.key?(:status)
      end
    end
  end
end
