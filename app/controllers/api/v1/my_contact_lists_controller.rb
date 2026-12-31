module Api
  module V1
    # The network lists of the CRM (Michael, 2026-12-24, lot 3), in the Contacts lens.
    #
    #   GET    /my/contact-lists                          the lists and their counts (the six of the mock-up the first time)
    #   POST   /my/contact-lists                          a new list (hub admins)
    #   GET    /my/contact-lists/{id}                     its members: skill, province, request_id (distance to a request)
    #   PATCH  /my/contact-lists/{id}                     name, description, colour, know-how (hub admins)
    #   DELETE /my/contact-lists/{id}                     the list and its entries, never the contacts (hub admins)
    #   POST   /my/contact-lists/{id}/entries             add a contact {contact_id, skills, note}
    #   PATCH  /my/contact-lists/{id}/entries/{entry_id}  skills, note
    #   DELETE /my/contact-lists/{id}/entries/{entry_id}  take them out of the list
    #   POST   /my/contact-requests/{id}/propose          « Ajouter à la demande »: a note on the requester's card, sent to nobody
    #
    # Writing is refused while an account is borrowed.
    class MyContactListsController < BaseController
      before_action { require_scope!(:contacto) }
      before_action :refuse_impersonation!, except: %i[index show]
      before_action :require_api_admin!, only: %i[create update destroy]
      before_action :load_list, only: %i[show update destroy add_entry update_entry remove_entry]

      def index
        ContactList.ensure_defaults!(current_hub)
        render json: { contact_lists: lists_json }
      end

      def show
        entries = @list.entries.includes(contact: { links_as_person: :organisation }).to_a
        request = params[:request_id].present? ? current_hub.contact_requests.open.find(params[:request_id]) : nil
        points = ContactPlace.points(entries.map(&:contact) + [ request&.contact ].compact)
        from = request && points[request.contact_id]
        rows = entries.map { |e| ContactListResource.entry(e, point: points[e.contact_id], from: from) }
        provinces = rows.filter_map { _1[:province] }.uniq.sort
        rows = rows.select { _1[:skills].include?(params[:skill]) } if params[:skill].present?
        rows = rows.select { _1[:province] == params[:province] } if params[:province].present?
        rows = from ? rows.sort_by { [ _1[:km] || 10_000, _1[:contact][:name] ] } : rows.sort_by { _1[:contact][:name].downcase }
        render json: { contact_list: {
          list: ContactListResource.summary(@list, entries.size),
          admin: admin?,
          provinces: provinces,
          rows: rows,
          request: request && { id: request.id, title: request.title, contact: request.contact.display_name, point: from },
          requests: current_hub.contact_requests.open.includes(:contact).order(created_at: :desc).limit(100).map { |r| { id: r.id, title: r.title, contact: r.contact.display_name } }
        } }
      end

      def create
        list = current_hub.contact_lists.new(list_params.merge(position: current_hub.contact_lists.maximum(:position).to_i + 1))
        return invalid(list) unless list.save

        render json: { contact_list: ContactListResource.summary(list, 0) }, status: :created
      end

      def update
        @list.assign_attributes(list_params)
        # Know-how taken out of the list leaves its members too.
        removed = @list.skills_was - @list.skills if @list.skills_changed?
        return invalid(@list) unless @list.save

        @list.entries.find_each { |e| e.update_columns(skills: e.skills - removed) } if removed.present?
        render json: { contact_list: ContactListResource.summary(@list, @list.entries.count) }
      end

      def destroy
        @list.destroy!
        head :no_content
      end

      def add_entry
        contact = current_hub.contacts.find_by(id: params[:contact_id])
        return render_error("contact_missing", :unprocessable_content) unless contact
        return render_error("already_in_list", :unprocessable_content) if @list.entries.exists?(contact: contact)

        entry = @list.entries.new(contact: contact, skills: Array(params[:skills]), note: params[:note].to_s)
        return invalid(entry) unless entry.save

        MunicipalityGeocodeJob.set(wait: 2.seconds).perform_later if (city = ContactPlace.city(contact)) && CommunePosition.unknown_city?(city)
        render json: { entry: ContactListResource.entry(entry, point: ContactPlace.points([ contact ])[contact.id]) }, status: :created
      end

      def update_entry
        entry = @list.entries.find(params[:entry_id])
        entry.skills = Array(params[:skills]) if params.key?(:skills)
        entry.note = params[:note].to_s if params.key?(:note)
        return invalid(entry) unless entry.save

        render json: { entry: ContactListResource.entry(entry, point: ContactPlace.points([ entry.contact ])[entry.contact_id]) }
      end

      def remove_entry
        @list.entries.find(params[:entry_id]).destroy!
        head :no_content
      end

      # « Ajouter à la demande »: written on the requester's card, linked to the
      # request. Nothing is sent to anybody (Michael, 2026-12-24: internal only).
      def propose
        request = current_hub.contact_requests.find(params[:id])
        contact = current_hub.contacts.find(params[:contact_id])
        name = ERB::Util.html_escape(contact.display_name)
        link = %(<a href="/app/contacts/#{contact.id}">#{name}</a>)
        body = I18n.t("contact_lists.proposed_html", contact: link, title: ERB::Util.html_escape(request.title))
        request.contact.interactions.create!(author: Current.user, kind: "note", occurred_at: Time.current, body: body, contact_request: request)
        render json: { proposed: true }, status: :created
      end

      private

      def load_list
        @list = current_hub.contact_lists.find(params[:id])
      end

      def admin? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false

      def lists_json
        counts = ContactListEntry.joins(:contact_list).where(contact_lists: { hub_id: current_hub.id }).group(:contact_list_id).count
        { admin: admin?, colors: ContactList::COLORS, lists: current_hub.contact_lists.ordered.map { |l| ContactListResource.summary(l, counts[l.id] || 0) } }
      end

      def list_params
        a = params.permit(:name, :description, :color).to_h.symbolize_keys
        a[:skills] = Array(params[:skills]) if params.key?(:skills)
        a
      end

      def invalid(record)
        render_error("invalid", :unprocessable_content, messages: record.errors.full_messages)
      end

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
