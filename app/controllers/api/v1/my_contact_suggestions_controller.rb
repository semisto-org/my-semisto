module Api
  module V1
    # « À compléter » (Contacts lens, Michael, 2026-12-30): what the domains, the
    # registrations and the shared mailboxes say of the cards of the hub.
    #
    #   GET  /my/contacts/suggestions           what is missing, and how complete the cards are
    #   POST /my/contacts/suggestions/refresh   look again now; {own_mailbox: true}: in the caller's own mailbox too
    #   POST /my/contacts/suggestions/accept    {items: [{id, details}]}: write them on the cards
    #   POST /my/contacts/suggestions/dismiss   {ids}: never propose them again
    #
    # What comes from an email is only shown, and decided, with the Mail space;
    # what comes from one's own mailbox, by its owner alone.
    class MyContactSuggestionsController < BaseController
      BATCH = 200

      before_action { require_scope!(:contacto) }
      before_action :refuse_impersonation!, except: :index

      def index = render_list

      def refresh
        own = ActiveModel::Type::Boolean.new.cast(params[:own_mailbox])
        return render_error("no_own_mailbox", :unprocessable_content) if own && own_mailbox.nil?

        ContactCompletion.new(current_hub).refresh!
        ContactCompletion.new(current_hub, own_mailbox: own_mailbox).refresh! if own
        render_list
      end

      def accept
        items = Array(params[:items]).first(BATCH).to_h { |i| [ i[:id].to_i, i[:details]&.permit(*DETAILS) || {} ] }
        accepted = 0
        refused = []
        suggestions.where(id: items.keys).includes(:contact, :organisation, :hub).order(:id).each do |suggestion|
          ContactCompletion::Accept.new(suggestion, by: Current.user, changes: items[suggestion.id]).call
          accepted += 1
        rescue ContactCompletion::Accept::Refused => e
          refused << { id: suggestion.id, reason: e.message }
        end
        render json: { accepted: accepted, refused: refused }
      end

      def dismiss
        dismissed = suggestions.where(id: Array(params[:ids]).first(BATCH)).each { _1.dismiss!(by: Current.user) }.size
        render json: { dismissed: dismissed }
      end

      private

      DETAILS = %i[name first_name last_name organisation phone city postal_code country].freeze
      private_constant :DETAILS

      def mail? = @current_api_token.scope?(:mail, current_hub)
      # Never in a borrowed account, nor without the Mail space.
      def own_mailbox
        return if !mail? || impersonating?

        @own_mailbox ||= current_hub.personal_mailboxes.confirmed.find_by(owner: Current.user)
      end

      def suggestions = current_hub.contact_suggestions.pending.readable(mail: mail?).where(mailbox_id: [ nil, own_mailbox&.id ].uniq)

      def render_list
        rows = suggestions.includes(:contact, :organisation).sort_by { |s| [ ContactSuggestion::KINDS.index(s.kind), s.contact&.display_name.to_s.downcase, s.id ] }
        render json: { contact_suggestions: {
          rows: rows.map { ContactSuggestionResource.row(_1) },
          coverage: ContactCompletion.new(current_hub).coverage,
          mail: mail?,
          own_mailbox: own_mailbox&.email_address,
          looked_at: current_hub.contact_suggestions.shared.maximum(:updated_at)
        } }
      end

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
