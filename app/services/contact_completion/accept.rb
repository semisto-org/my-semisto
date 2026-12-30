class ContactCompletion
  # Writes a suggestion on the card, with its trace in the activity. What the
  # card got in the meantime is never replaced.
  class Accept
    # A suggestion that cannot be written, and why.
    class Refused < StandardError; end

    def initialize(suggestion, by:, changes: {})
      @suggestion = suggestion
      @by = by
      @details = suggestion.details.merge(changes.to_h.stringify_keys.slice(*suggestion.details.keys)).transform_values { _1.to_s.squish }
      @contact = suggestion.contact
    end

    def call
      ContactSuggestion.transaction do
        @suggestion.lock!
        raise Refused, "already_decided" unless @suggestion.status == "pending"

        case @suggestion.kind
        when "organisation" then link_organisation
        when "name" then write(@details.slice("first_name", "last_name"))
        when "phone" then write(@details.slice("phone"), unless_filled: %w[phone])
        when "place" then write(@details.slice("postal_code", "city", "country"), unless_filled: %w[city postal_code])
        when "email" then add_email
        when "new_contact" then create_contact
        end
        @suggestion.update!(status: "accepted", details: @details, contact: @contact, decided_by: @by, decided_at: Time.current)
      end
      @contact
    rescue ActiveRecord::RecordInvalid => e
      raise Refused, e.record.errors.full_messages.to_sentence
    end

    private

    def link_organisation
      group = @suggestion.organisation || organisation_named(@details["name"]) or raise Refused, "organisation_name_missing"
      return if ContactLink.exists?(person: @contact, organisation: group)

      ContactLink.create!(person: @contact, organisation: group)
      @contact.recording_for_spine&.record_event!(actor: @by, action: "updated", details: { "fields" => [ "organisations" ], "source" => "completion" })
    end

    def add_email
      email = @details["email"].downcase
      contacts = MailContacts.new(@suggestion.hub)
      contacts.add_email!(@contact, email) unless contacts.known(email)
    end

    def create_contact
      raise Refused, "name_missing" if @details.values_at("first_name", "last_name", "organisation").all?(&:blank?)

      @contact = MailContacts.new(@suggestion.hub).create!(**%i[first_name last_name email organisation phone city].index_with { @details[_1.to_s].to_s })
    end

    def write(fields, unless_filled: [])
      return if unless_filled.any? { @contact.public_send(_1).present? }

      @contact.update!(fields.compact_blank)
      @contact.record_update_event!(actor: @by, source: "completion")
    end

    def organisation_named(name)
      return if name.blank?

      MailContacts.new(@suggestion.hub).organisation_named(name) || @suggestion.hub.contacts.create!(kind: "organisation", organisation_name: name)
    end
  end
end
