module Api
  module V1
    # « Cités dans cette réunion » (Michael, 2026-12-24, CRM lot 4).
    #
    #   GET  /my/meetings/:id/contacts                    the hub's contacts named in the minutes and the points
    #   POST /my/meetings/:id/contacts/:contact_id/attach the meeting goes on their card, with the sentence
    #
    # Both the meeting (`projecto`, the meeting page's own guard) and the
    # Contacts lens (`contacto`): who cannot open the cards does not learn which
    # contacts a meeting names. Attaching is refused while an account is
    # borrowed, like any trace written on a card.
    class MyMeetingContactsController < BaseController
      before_action { require_scope!(:projecto) }
      before_action { require_scope!(:contacto) }
      before_action :refuse_impersonation!, only: :attach

      def index
        render json: { meeting_contacts: reader.cited.map { |c| cited_json(c) } }
      end

      def attach
        contact = Current.hub.contacts.find(params[:contact_id])
        interaction = reader.attach!(contact, by: Current.user)
        return render_error("not_cited", :unprocessable_content) unless interaction

        render json: { meeting_contact: cited_json(MeetingContacts::Cited.new(contact: contact, excerpt: nil, attached: true)) }, status: :created
      end

      private

      def reader
        @reader ||= MeetingContacts.new(meeting.recordable, hub: Current.hub)
      end

      def meeting
        recording = openable_recordings.where(recordable_type: "ScheduleEntry").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        recording
      end

      def cited_json(cited)
        contact = cited.contact
        {
          id: contact.id,
          name: contact.display_name,
          kind: contact.kind,
          url: "/app/contacts/#{contact.id}",
          excerpt: cited.excerpt,
          attached: cited.attached
        }
      end

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
