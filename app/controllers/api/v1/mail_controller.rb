module Api
  module V1
    class MailController < MailBaseController
      # While the space is open it asks for news every few seconds; Gmail is
      # asked at most this often, however many people are looking.
      SYNC_EVERY = 15.seconds

      def show = render(json: { mail: space.overview })

      def recipients = render(json: { recipients: space.recipients(params[:q]) })

      def senders = render(json: { senders: space.senders(mail_search, typed: params[:sender], mailbox_id: params[:mailbox_id]) })

      def sync
        space.open_mailboxes.active.where("synced_at IS NULL OR synced_at < ?", SYNC_EVERY.ago).each { |mailbox| MailboxSyncJob.perform_later(mailbox) }
        head :accepted
      end
    end
  end
end
