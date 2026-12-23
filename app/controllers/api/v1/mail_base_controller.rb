module Api
  module V1
    # The Mail space (2026-12-23). Whoever has the Mail lens in the hub opens all
    # its shared mailboxes; anything else is a 404.
    class MailBaseController < BaseController
      before_action { require_scope!(:mail) }

      private

      def space = @space ||= MailSpace.new(user: Current.user, hub: current_hub)
    end
  end
end
