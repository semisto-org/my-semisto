class OpenapiGenerator
  module Paths
    # 2026-11-27 — l'inscription PUBLIQUE à un événement (chantiers
    # participatifs, journées bénévoles) : le formulaire et ses inscriptions.
    # Scope projecto ; borné aux événements que le porteur voit.
    module EventRegistrations
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze

      def self.paths
        {
          "/event_registration_forms" => {
            "get" => { "summary" => "Public registration forms of the events the bearer sees. Filter with recording_id " \
                                    "(the event's recording). Each carries public_url, open (enabled, event neither " \
                                    "cancelled nor past), registrations_count and emails (comma-separated, ready to paste " \
                                    "as recipients).",
                       "parameters" => [ query("recording_id", type: "integer") ] },
            "post" => { "summary" => "Open public registrations on an event (recording_id required). Idempotent: an " \
                                     "existing form is returned (200) and re-enabled; a new one answers 201.",
                        "parameters" => [ query("recording_id", type: "integer", required: true) ] }
          },
          "/event_registration_forms/{id}" => {
            "get" => { "summary" => "One registration form.", "parameters" => [ ID ] },
            "patch" => { "summary" => "Configure the form: title, description (HTML), enabled (open or close), " \
                                      "phone_requirement (hidden|optional|required), submit_label, thank_you_title, " \
                                      "thank_you_message (HTML), practical_info (HTML, in the confirmation and reminder " \
                                      "emails), fields (array, REPLACES the custom fields: {id?, kind, label, help?, " \
                                      "required?, options?} with kind in #{EventRegistrationForm::KINDS.join('|')}; options " \
                                      "one per line for choice kinds; keep id to keep answers). 422 invalid.",
                         "parameters" => [ ID ] }
          },
          "/event_registrations" => {
            "get" => { "summary" => "Registrations, oldest first, active only unless include_cancelled=true. Filter with " \
                                    "form_id or recording_id. answers maps each custom field label to a readable answer.",
                       "parameters" => [ query("form_id", type: "integer"), query("recording_id", type: "integer"),
                                         query("include_cancelled", type: "boolean") ] }
          },
          "/event_registrations/{id}" => {
            "get" => { "summary" => "One registration.", "parameters" => [ ID ] },
            "patch" => { "summary" => "Set attendance (attendance=present|excused|absent, the wanted value; excused = absent but warned, " \
                                      "thanked like attendees; checked_in=true|false still works) or unregister (cancelled=true: " \
                                      "the trace stays and the address can register again). Registering is the public " \
                                      "form's own gesture.",
                         "parameters" => [ ID, query("attendance"), query("checked_in", type: "boolean"), query("cancelled", type: "boolean") ] }
          }
        }
      end

      def self.schemas
        {
          "EventRegistrationForm" => {
            "type" => "object",
            "properties" => {
              "id" => { "type" => "integer" }, "recording_id" => { "type" => "integer" },
              "enabled" => { "type" => "boolean" }, "open" => { "type" => "boolean" },
              "public_url" => { "type" => "string" }, "title" => { "type" => "string", "nullable" => true },
              "phone_requirement" => { "type" => "string", "enum" => EventRegistrationForm::PHONE_REQUIREMENTS },
              "fields" => { "type" => "array", "items" => { "type" => "object" } },
              "registrations_count" => { "type" => "integer" }, "emails" => { "type" => "string" }
            }
          },
          "EventRegistration" => {
            "type" => "object",
            "properties" => {
              "id" => { "type" => "integer" }, "form_id" => { "type" => "integer" },
              "first_name" => { "type" => "string" }, "last_name" => { "type" => "string" },
              "email" => { "type" => "string" }, "phone" => { "type" => "string", "nullable" => true },
              "answers" => { "type" => "object" },
              "cancelled_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
              "checked_in_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
              "excused_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
              "attendance" => { "type" => "string", "enum" => %w[present excused absent] }
            }
          }
        }
      end

      def self.query(name, type: "string", required: false)
        { "name" => name, "in" => "query", "required" => required, "schema" => { "type" => type } }
      end
    end
  end
end
