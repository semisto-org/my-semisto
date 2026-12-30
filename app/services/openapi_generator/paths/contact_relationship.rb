class OpenapiGenerator
  module Paths
    # The « Relation » tab of a contact's card (2026-12-24, CRM lot 1).
    module ContactRelationship
      LENS = "Contacts lens of the hub (403 insufficient_scope), scope `contacto`.".freeze
      WRITE = "Refused in an impersonated session (403 impersonation_refused).".freeze
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      PERSON = "{id, name, short_name, handle (to call them by « @handle »)}".freeze
      INTERACTION = "{id, interaction_id, type: interaction, kind (call, meeting, email, visit, linkedin, note), at, author #{PERSON}, body_html, body_source_html, mine, automatic: false}".freeze
      TASK = "{id, title, done, due_on, url, place (null: a reminder of one's own), assignee #{PERSON}, created_at}".freeze

      def self.path_id(name) = ID.merge("name" => name)

      def self.paths
        {
          "/my/contacts/{id}/relationship" => { "get" => {
            "summary" => "The relationship with them, in one place: {contact_relationship {contact {id, first_name, person}, referent (null, or #{PERSON}: who follows it), people [#{PERSON}] (who may follow it), me (the caller's id), " \
                         "organisations [{id, name, url, logo_url, role, people}] (of a person), tasks [#{TASK}] (the next actions the caller may open, open ones first, done ones kept a week), " \
                         "feed (newest first: interactions #{INTERACTION}; emails {id, type: email, at, title, snippet, mailbox (null: a personal box), messages, url} with the Mail lens; " \
                         "registrations {id, type: registration, at, title, url, from, status} with the Academy lens; and {type: created, at}), kinds, sources {mail, academy}}}. #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contacts/{id}/nova-summary" => {
            "get" => {
              "summary" => "« Où en est-on » written by Nova: {nova_summary {state (null: never asked, working, ready, failed), body (when ready), at, asker #{PERSON}, " \
                           "outdated (something was noted since), available (Nova is configured)}}. She reads the notes, requests, next actions and organisations only. #{LENS}",
              "parameters" => [ ID ]
            },
            "post" => {
              "summary" => "Ask Nova for it again: 202 {nova_summary} (state working). 503 nova_unavailable. Nothing is written on the card. #{WRITE} #{LENS}",
              "parameters" => [ ID ]
            }
          },
          "/my/contacts/{id}/interactions" => { "post" => {
            "summary" => "Note what was said with them. Body: {kind (call, meeting, email, visit, linkedin, note), occurred_at (a day, or a time; now by default), body (HTML; « @name » notifies a colleague)}. " \
                         "201 {interaction #{INTERACTION}}. 422 invalid. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contacts/{id}/interactions/{interaction_id}" => {
            "patch" => { "summary" => "Correct one's own note. Body: as POST, every field optional. 403 author_only. #{WRITE} #{LENS}", "parameters" => [ ID, path_id("interaction_id") ] },
            "delete" => { "summary" => "Remove one's own note. 204. 403 author_only. #{WRITE} #{LENS}", "parameters" => [ ID, path_id("interaction_id") ] }
          },
          "/my/contacts/{id}/referent" => { "patch" => {
            "summary" => "Who follows the relationship. Body: {user_id} (a person of the hub with the Contacts lens; null for nobody). Returns {referent}. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contacts/{id}/organisations/{organisation_id}" => { "patch" => {
            "summary" => "What the person does in that organisation. Body: {role} (120 characters at most, empty to remove). Returns {role}. 404 when they are not linked. #{WRITE} #{LENS}",
            "parameters" => [ ID, path_id("organisation_id") ]
          } },
          "/my/contacts/task-places" => { "get" => {
            "summary" => "Where a next action may go: {places [{value, name, kind (mine: a reminder to oneself, collective: a list of the hub's tasks, project)}]}. #{LENS}"
          } },
          "/my/contacts/task-people" => { "get" => {
            "summary" => "Who may be given it there: {people [{id, name}]}, empty for a reminder. 422 place_refused. #{LENS}",
            "parameters" => [ { "name" => "place", "in" => "query", "required" => true, "description" => "a value of /my/contacts/task-places", "schema" => { "type" => "string" } } ]
          } },
          "/my/contacts/{id}/tasks" => { "post" => {
            "summary" => "Fix the next action with them: a task where tasks live, whose details lead back to the card. Body: {title, place, due_on, assignee_id}. 201 {task #{TASK}}. " \
                         "422 title_missing, place_refused, not_a_member. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contacts/{id}/tasks/{task_id}/done" => { "post" => {
            "summary" => "Check it, where it lives. Returns {task #{TASK}}. #{WRITE} #{LENS}",
            "parameters" => [ ID, path_id("task_id") ]
          } },
          "/my/meetings/{id}/contacts" => { "get" => {
            "summary" => "The hub's contacts cited in a meeting (its minutes, the description and shared note of each point), by full name, accents and case aside; the hub's own members left out. " \
                         "{meeting_contacts [{id, name, kind (person, organisation), url, excerpt (the sentence where they are named), attached (already on their card)}]}. " \
                         "Needs the meeting (scope `projecto`) and the #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/meetings/{id}/contacts/{contact_id}/attach" => { "post" => {
            "summary" => "Attach the meeting to that contact's card: an interaction of kind meeting on the meeting's day, with the sentence and a link back. Once per meeting and contact. " \
                         "201 {meeting_contact}. 422 not_cited. #{WRITE} Needs the meeting (scope `projecto`) and the #{LENS}",
            "parameters" => [ ID, path_id("contact_id") ]
          } }
        }
      end
    end
  end
end
