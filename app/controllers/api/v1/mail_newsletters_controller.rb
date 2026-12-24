module Api
  module V1
    # The letters filed out of the mailboxes. Whoever opens the Mail space may file
    # one or take it back; it is signed, and nobody does it in someone else's name.
    class MailNewslettersController < MailBaseController
      before_action :require_screen!, except: %i[index preview]
      before_action(except: %i[index preview]) { render_error("impersonation_refused", :forbidden) if impersonating? }

      rescue_from(MailNewsletter::Refused) { |e| render_error(e.message, e.message == "being_moved" ? :conflict : :unprocessable_content) }

      def index = render(json: { newsletters: space.newsletters })

      # GET /mail/conversations/:id/newsletter : what filing it would do.
      def preview
        newsletter = MailNewsletter.of(conversation)
        ids = newsletter.received_ids | [ conversation.id ]
        by_mailbox = MailConversation.where(id: ids).group(:mailbox_id).count
        render json: { newsletter: {
          name: newsletter.name, by: newsletter.list_id || newsletter.lists_only ? "list" : "sender", sender: newsletter.sender_email, issues: ids.size,
          mailboxes: space.mailboxes.select { |m| by_mailbox.key?(m.id) }.map { |m| { name: m.name, issues: by_mailbox[m.id] } }
        } }
      end

      # POST /mail/conversations/:id/newsletter
      def create
        raise MailNewsletter::Refused, "being_moved" if conversation.moving?

        newsletter = MailNewsletter.file!(conversation, by: Current.user)
        render json: { newsletter: { id: newsletter.id, name: newsletter.name, issues: newsletter.conversations.visible.count } }
      end

      def destroy
        restored = newsletter.conversations.visible.count
        newsletter.undo!
        render json: { restored: restored }
      end

      def unsubscribe
        pages = newsletter.unsubscription.ways.select { |w| w[:way] == "page" }.map { |w| w.slice(:mailbox, :url) }
        left = newsletter.unsubscription.call
        return render_error("unsubscribe_refused", :bad_gateway) if left.empty?

        newsletter.update!(unsubscribed_at: Time.current, unsubscribed_by: Current.user)
        render json: { left: left, pages: pages, unsubscribed: { at: newsletter.unsubscribed_at.iso8601, by: MailSpace.person(Current.user) } }
      end

      private

      def conversation = @conversation ||= space.conversations.includes(:mailbox).find(params[:id])
      def newsletter = @newsletter ||= MailNewsletter.where(hub: current_hub).find(params[:id])
    end
  end
end
