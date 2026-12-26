module Api
  module V1
    # The Mail space (2026-12-23). Whoever has the Mail lens in the hub opens all
    # its shared mailboxes, and their own; anything else is a 404. Someone who
    # borrows an account does not open its personal mailbox.
    class MailBaseController < BaseController
      before_action { require_scope!(:mail) }

      private

      def space = @space ||= MailSpace.new(user: Current.user, hub: current_hub, private: !impersonating?)

      def mail_search
        MailSearch.new(query: params[:q], from: params[:from], since: params[:since], through: params[:through], files: ActiveModel::Type::Boolean.new.cast(params[:files]))
      end
    end
  end
end
