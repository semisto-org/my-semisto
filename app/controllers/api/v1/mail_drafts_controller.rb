module Api
  module V1
    # The drafts of the Mail space. Claude leaves one through its connector
    # (Michael, 2026-12-24), with the token of whoever asked for it, and may
    # correct it when they ask for another version. It stops there: a person sends
    # it (`MailDeliveriesController`) or throws it away, from the screen.
    class MailDraftsController < MailBaseController
      include MailWriting

      before_action(only: %i[create update destroy restore]) { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :require_screen!, only: %i[destroy restore]
      before_action :set_draft, only: %i[show update destroy]

      def index = render(json: { drafts: space.drafts.standing.recent_first.map { |d| resource(d) } })
      def show = render(json: { draft: resource(@draft) })

      # POST {conversation_id | mailbox_id + subject, to, cc, bcc, body, files}
      def create
        conversation = params[:conversation_id].present? ? space.conversations.find(params[:conversation_id]) : nil
        mailbox = conversation ? nil : space.open_mailboxes.find(params.require(:mailbox_id))
        raise Refused.new("being_moved", :conflict) if conversation&.moving?
        raise Refused, "newsletter" if conversation&.newsletter

        written = email
        unless params.key?(:to)
          written[:to_people] = conversation&.reply_to&.fetch(:to) || []
          written[:cc_people] = conversation&.reply_to&.fetch(:cc) || [] unless params.key?(:cc)
        end
        draft = MailDraft.create!(written.merge(mail_conversation: conversation, mailbox: mailbox, author: Current.user, source: "claude"))
        render json: { draft: resource(draft) }, status: :created
      end

      # PATCH {version, and any of mailbox_id (of a new email), to, cc, bcc, subject, body, files}
      # The screen says which version it changes; two writers never erase each other.
      def update
        raise Refused.new("not_yours", :forbidden) unless screen_session? || (@draft.source == "claude" && @draft.author_id == Current.user.id)

        @draft.with_lock do
          raise Refused.new("gone", :conflict) unless standing?
          raise Refused, "finish_in_gmail" if @draft.gmail_only
          raise Refused.new("draft_changed", :conflict) if (screen_session? || params.key?(:version)) && @draft.version != params[:version].to_i

          @draft.mailbox = space.open_mailboxes.find(params[:mailbox_id]) if params[:mailbox_id].present? && @draft.mail_conversation.nil?
          @draft.write!(changes)
        end
        render json: { draft: resource(@draft) }
      end

      def destroy
        @draft.with_lock do
          raise Refused.new("gone", :conflict) unless standing?

          @draft.discard!
        end
        head :no_content
      end

      # « Annuler », a few seconds later.
      def restore
        draft = space.drafts.where.not(discarded_at: nil).find(params[:id])
        raise Refused.new("gone", :conflict) if draft.deliveries.where(status: "sent").exists?

        draft.restore!
        render json: { draft: resource(draft) }
      end

      private

      def set_draft
        @draft = space.drafts.kept.find(params[:id])
      end

      def standing? = MailDraft.standing.exists?(@draft.id)

      # A text one has emptied is still a draft.
      def changes
        asked = email(@draft, blank: true)
        { to: :to_people, cc: :cc_people, bcc: :bcc_people, subject: :subject, body: :body_text, files: :files }.filter_map { |key, column| [ column, asked[column] ] if params.key?(key) }.to_h
      end

      def resource(draft) = MailDraftResource.new(draft, base_url: request.base_url).as_json
    end
  end
end
