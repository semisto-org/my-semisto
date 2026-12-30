class OpenapiGenerator
  module Paths
    # « À compléter » (Contacts lens, 2026-12-30).
    module ContactSuggestions
      LENS = "Contacts lens of the hub (403 insufficient_scope), scope `contacto`. Rows of source mail need the scope `mail` too: without it they are left out.".freeze
      WRITE = "Refused in an impersonated session (403 impersonation_refused).".freeze
      CARD = "{id, name, email, person, url}".freeze
      ROW = "{id, kind (organisation, name, phone, email, place, new_contact), source (domain, registration, mail), evidence (the domain or the mailbox), seen_on, " \
            "contact #{CARD} or null, organisation #{CARD} or null (its card when it exists), details (organisation {name}, name {first_name, last_name}, phone {phone}, email {email}, " \
            "place {postal_code, city, country}, new_contact {email, first_name, last_name, organisation, phone, city}), own (read in the caller's own mailbox: nobody else sees it)}".freeze
      LIST = "{contact_suggestions {rows [#{ROW}], coverage {people, with_organisation, with_email, with_phone, with_city, organisations, with_people}, mail, own_mailbox (the address of the caller's own mailbox, or null), looked_at}}".freeze

      def self.paths
        {
          "/my/contacts/suggestions" => { "get" => { "summary" => "What is missing on the cards and that My Semisto knows: #{LIST}. #{LENS}" } },
          "/my/contacts/suggestions/refresh" => { "post" => { "summary" => "Look again now (done every night). Body: {own_mailbox (true: read the caller's own mailbox too, 422 no_own_mailbox)}; what it says is shown to its owner alone, and it is never read otherwise. Returns #{LIST}. Writes nothing on a card. #{WRITE} #{LENS}" } },
          "/my/contacts/suggestions/accept" => { "post" => {
            "summary" => "Write suggestions on the cards. Body: {items [{id, details (what to correct first, same keys as the row)}]}, 200 at most. A field filled in the meantime is " \
                         "kept. Returns {accepted, refused [{id, reason}]} (organisation_name_missing, name_missing, already_decided, or the message of the card). #{WRITE} #{LENS}"
          } },
          "/my/contacts/suggestions/dismiss" => { "post" => { "summary" => "Set them aside for good. Body: {ids}. Returns {dismissed}. #{WRITE} #{LENS}" } }
        }
      end
    end
  end
end
