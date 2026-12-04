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
          # v2 : l'éditeur React du formulaire (`/app/events/{id}/registration-form`).
          "/my/events/{id}/registration_form/editor" => {
            "get" => { "summary" => "What the v2 registration form editor reads, as the v1 /schedule_entries/{id}/registration_form/edit " \
                                    "screen ({id} = the ScheduleEntry recording; openable in the X-Hub-Id hub, calendar tool on, AND " \
                                    "the bearer writes in its project, else 404). registration_form {event {id, title, url, hub_id, " \
                                    "cancelled}, persisted (false: the defaults of a form not yet created), preview_url (the public " \
                                    "page, null until created), title, description_html, phone_requirement, fields [{id, kind, label, " \
                                    "help, required, options []}], submit_label, thank_you_title, thank_you_message_html, " \
                                    "practical_info_html, enabled, kinds [{value, label, choice}], phone_requirements [{value, label}], " \
                                    "max_fields, placeholders {title, submit_label, thank_you_title, thank_you_message, description, " \
                                    "practical_info}}. Rich texts are sanitized.",
                       "parameters" => [ ID ] },
            "patch" => { "summary" => "Save the form (creates it when missing), as the v1 editor does: title, description (HTML), " \
                                      "enabled, phone_requirement (#{EventRegistrationForm::PHONE_REQUIREMENTS.join('|')}), submit_label, " \
                                      "thank_you_title, thank_you_message (HTML), practical_info (HTML), fields (array, REPLACES the " \
                                      "custom fields in this order: {id?, kind (#{EventRegistrationForm::KINDS.join('|')}), label, help?, " \
                                      "required?, options (array, or one per line) for choice kinds}; keep id to keep answers). Short " \
                                      "texts are squished (200 chars). 422 invalid with fields [{index, attribute (label|options), " \
                                      "message}] and messages; 403 impersonation_refused while impersonating. Answers the editor and a notice.",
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
