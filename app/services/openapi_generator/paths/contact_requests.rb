class OpenapiGenerator
  module Paths
    # The requests of the CRM (2026-12-24, lot 2). Design Labs requests stay in Terranova.
    module ContactRequests
      LENS = "Contacts lens of the hub (403 insufficient_scope), scope `contacto`.".freeze
      WRITE = "Refused in an impersonated session (403 impersonation_refused).".freeze
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      PERSON = "{id, name, short_name, handle}".freeze
      ROW = "{id, title, status (new, first_contact, offer_sent, won, lost, dropped), origin (email, phone, website, event, semisto_day, word_of_mouth, other), " \
            "pole {id, key, label}, amount_cents (excl. VAT), contact {id, name, url, person}, organisation {id, name, role}, owner #{PERSON}, interested [#{PERSON}], " \
            "interested_by_me, offer_sent_at, follow_up_on (postponed to that day), follow_up_due, days_without_news (of an offer sent), reminded_at (its owner was told), " \
            "loss_reason, created_at, closed_at}".freeze
      DETAIL = "#{ROW.delete_suffix('}')}, exchanges [{id, kind, at, author, text}] (the last five on the person's card)}".freeze
      FIELDS = "title, status, origin, pole_id (not the Design Labs pole), owner_id (a person with the Contacts lens; null for nobody), amount_cents, loss_reason (needed when lost)".freeze

      def self.query(name, description) = { "name" => name, "in" => "query", "required" => false, "description" => description, "schema" => { "type" => "string" } }

      def self.paths
        {
          "/my/contact-requests" => {
            "get" => {
              "summary" => "The requests: {contact_requests {view, counts {open, won, closed, all}, follow_ups (offers to follow up), rows [#{ROW}], " \
                           "options {statuses, origins [{value, label}], poles, people, me}}}. #{LENS}",
              "parameters" => [ query("view", "open (default), won, closed (lost or dropped), all"), query("pole_id", "a pole"), query("owner_id", "a person, or none"), query("origin", "an origin") ]
            },
            "post" => { "summary" => "Open a request. Body: {contact_id, #{FIELDS}}; the owner is the caller unless owner_id is given. 201 {contact_request #{DETAIL}}. 422 contact_missing, invalid. #{WRITE} #{LENS}" }
          },
          "/my/contact-requests/dashboard" => { "get" => {
            "summary" => "The figures of a year, by the day requests came in: {contact_dashboard {year, years, poles, totals {received, won, lost, dropped, open, " \
                         "won_rate (won among the decided, %), median_days_to_first_contact, waiting_first_contact, amount_won_cents}, months [{month, received, won, lost, dropped, open}], " \
                         "by_pole [{pole, ...totals}], origins [{value, label, count}], loss_reasons [{reason, count}]}}. Design Labs requests are counted in Terranova. #{LENS}",
            "parameters" => [ query("year", "default: this year"), query("pole_id", "one pole") ]
          } },
          "/my/contact-requests/follow-ups" => { "get" => {
            "summary" => "« À relancer »: the offers sent without news for 14 days, or whose postponed day has come, longest first: " \
                         "{contact_follow_ups {mine, all, rows [#{ROW}], postpone_days}}. Nothing is sent to the client. #{LENS}",
            "parameters" => [ query("mine", "1 for the caller's own") ]
          } },
          "/my/contact-requests/{id}" => {
            "get" => { "summary" => "A request: {contact_request #{DETAIL}, options}. #{LENS}", "parameters" => [ ID ] },
            "patch" => { "summary" => "Change it. Body: any of {#{FIELDS}}. Returns {contact_request}. 422 loss_reason_missing, invalid. #{WRITE} #{LENS}", "parameters" => [ ID ] }
          },
          "/my/contact-requests/{id}/interest" => { "post" => { "summary" => "« Ça m'intéresse », or no longer. Returns {contact_request}. #{WRITE} #{LENS}", "parameters" => [ ID ] } },
          "/my/contact-requests/{id}/take" => { "post" => { "summary" => "« Je m'en charge »: the caller becomes its owner. Returns {contact_request}. #{WRITE} #{LENS}", "parameters" => [ ID ] } },
          "/my/contact-requests/{id}/follow-up" => { "post" => {
            "summary" => "Note the follow-up: an exchange on the person's card ({kind, body} HTML), and the 14 days start again. Returns {contact_request}. 422 invalid. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contact-requests/{id}/postpone" => { "post" => {
            "summary" => "Back in « À relancer » in {days} (1 to 90). Returns {contact_request}. 422 invalid_days. #{WRITE} #{LENS}", "parameters" => [ ID ]
          } }
        }
      end
    end
  end
end
